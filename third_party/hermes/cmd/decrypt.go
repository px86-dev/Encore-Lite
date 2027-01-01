package cmd

import (
	"context"
	"errors"
	"fmt"
	"io"
	"path/filepath"
	"strings"

	"github.com/majd/hermes/internal/macosfairplay/fairplay"
	macosruntime "github.com/majd/hermes/internal/macosfairplay/runtime"
	"github.com/majd/hermes/internal/runtimefairplay"
	"github.com/majd/hermes/internal/storeaccount"
)

func decryptPackage(ctx context.Context, progress io.Writer, ipaPath string, options options) (*fairplay.DecryptResult, error) {
	outputPath, err := decryptOutputPath(ipaPath, options.outputPath)
	if err != nil {
		return nil, err
	}
	machineID, err := runtimeMachineID(options.hardwareInterface)
	if err != nil {
		return nil, err
	}
	defer func() { clear(machineID) }()
	owner, err := runtimefairplay.PackageOwner(ipaPath)
	if err != nil {
		return nil, err
	}
	machineID = runtimefairplay.CachedMachineID(owner, machineID)
	result, found, err := decryptCachedPackage(ctx, progress, ipaPath, outputPath, owner, machineID)
	if err != nil || found {
		return result, err
	}
	session, err := acquireSession(ctx, progress, machineID)
	if err != nil {
		return nil, err
	}
	defer session.Clear()
	if uint32(session.DSID()) != owner {
		return nil, errors.New("the authenticated Apple Account does not own this IPA; retry with the account used to download the app")
	}
	return provisionAndDecrypt(ctx, progress, ipaPath, outputPath, machineID, session)
}

func provisionAndDecrypt(ctx context.Context, progress io.Writer, inputPath, outputPath string, machineID []byte, session *storeaccount.Session) (*fairplay.DecryptResult, error) {
	sidb, err := runtimefairplay.Provision(ctx, runtimefairplay.Options{
		Session: session, MachineID: machineID, Progress: progress,
	})
	if err != nil {
		return nil, err
	}
	defer clear(sidb)
	// Cache the SIDB as soon as provisioning succeeds, before decryption, so a
	// later decrypt failure does not force the expensive re-provisioning.
	if _, cacheErr := runtimefairplay.SaveCachedState(session.DSID(), machineID, sidb); cacheErr != nil {
		_, _ = fmt.Fprintf(progress, "warning: could not cache SIDB: %v\n", cacheErr)
	}
	result, err := decryptWithSIDB(ctx, progress, inputPath, outputPath, sidb, machineID)
	if err != nil {
		return nil, err
	}
	return result, nil
}

func decryptCachedPackage(ctx context.Context, progress io.Writer, inputPath, outputPath string, owner uint32, machineID []byte) (*fairplay.DecryptResult, bool, error) {
	cached, err := runtimefairplay.LoadCachedState(owner, machineID)
	if errors.Is(err, runtimefairplay.ErrCachedStateNotFound) {
		return nil, false, nil
	}
	if err != nil {
		return nil, false, err
	}
	defer cached.Clear()
	result, err := decryptWithSIDB(ctx, progress, inputPath, outputPath, cached.SIDB, machineID)
	if err == nil {
		return result, true, nil
	}
	if !macosruntime.IsStateError(err) {
		return nil, false, err
	}
	_, _ = fmt.Fprintln(progress, "cached SIDB does not contain this app; refreshing account state")
	return nil, false, nil
}

func decryptWithSIDB(ctx context.Context, progress io.Writer, inputPath, outputPath string, sidb, machineID []byte) (*fairplay.DecryptResult, error) {
	return macosruntime.DecryptWithState(ctx, macosruntime.Options{
		InputPath: inputPath, OutputPath: outputPath, Progress: progress,
	}, sidb, machineID)
}

func decryptOutputPath(inputPath, requested string) (string, error) {
	if requested != "" {
		return requested, nil
	}
	return defaultDecryptOutputPath(inputPath)
}

func defaultDecryptOutputPath(sourcePath string) (string, error) {
	cleaned := filepath.Clean(sourcePath)
	base := filepath.Base(cleaned)
	extension := filepath.Ext(base)
	name := strings.TrimSuffix(base, extension)
	if name == "" || name == "." || name == string(filepath.Separator) {
		return "", errors.New("derive output IPA path from an invalid input path")
	}
	return filepath.Join(filepath.Dir(cleaned), name+"-decrypted"+extension), nil
}
