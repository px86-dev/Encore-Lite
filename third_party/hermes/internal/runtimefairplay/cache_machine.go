package runtimefairplay

import (
	"encoding/hex"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"time"
)

// CachedMachineID returns the machine identity to use for an account: the one it
// was set up with last on this device, or current if it never was.
//
// Encore: an iPhone gives its Wi-Fi interface another (private) hardware address
// on every network. The state belongs to the address it was made with, which need
// not be the present one, so after a change of networks it is still good, and
// making it again takes minutes.
func CachedMachineID(owner uint32, current []byte) []byte {
	root, err := accountsRoot()
	if err != nil {
		return current
	}
	return cachedMachineID(root, owner, current)
}

func cachedMachineID(root string, owner uint32, current []byte) []byte {
	if owner == 0 || validateMachineID(current) != nil {
		return current
	}
	accounts, err := os.ReadDir(root)
	if err != nil {
		return current
	}
	var newest time.Time
	found := current
	for _, account := range accounts {
		dsid, parseErr := strconv.ParseUint(account.Name(), 10, 64)
		if parseErr != nil || uint32(dsid) != owner {
			continue
		}
		if _, statErr := os.Stat(cachedStatePath(root, dsid, current)); statErr == nil {
			return current
		}
		states, readErr := os.ReadDir(filepath.Join(root, account.Name(), stateCacheDirectory))
		if readErr != nil {
			continue
		}
		for _, state := range states {
			name, isState := strings.CutSuffix(state.Name(), ".sidb")
			machineID, decodeErr := hex.DecodeString(name)
			info, infoErr := state.Info()
			if !isState || decodeErr != nil || infoErr != nil || !info.Mode().IsRegular() || validateMachineID(machineID) != nil {
				continue
			}
			if info.ModTime().After(newest) {
				newest, found = info.ModTime(), machineID
			}
		}
	}
	return append([]byte(nil), found...)
}
