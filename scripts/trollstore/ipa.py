"""Safe IPA extraction and repacking.  The input IPA is never modified."""
import os
import shutil
import stat
import zipfile


class IPAError(ValueError):
    pass


def extract_ipa(ipa_path, dest):
    """Extract an IPA into dest, refusing path traversal and absolute paths.

    Symlinks are recreated as symlinks (framework bundles use them); other
    special files are refused."""
    if not os.path.isfile(ipa_path):
        raise IPAError('IPA not found: %s' % ipa_path)
    os.makedirs(dest, exist_ok=True)
    dest_real = os.path.realpath(dest)
    try:
        archive = zipfile.ZipFile(ipa_path)
    except zipfile.BadZipFile as e:
        raise IPAError('not a valid IPA (zip): %s' % e)
    with archive:
        bad = archive.testzip()
        if bad is not None:
            raise IPAError('corrupt zip entry: %s' % bad)
        seen = set()
        for info in archive.infolist():
            name = info.filename
            if not name:
                continue
            # A repeated name lets a later entry write through a symlink an
            # earlier entry planted; no legitimate IPA repeats entries.
            if name.rstrip('/') in seen:
                raise IPAError('duplicate entry in IPA: %r' % name)
            seen.add(name.rstrip('/'))
            if name.endswith('/'):
                continue
            parts = name.split('/')
            if name.startswith('/') or '..' in parts or '' in parts[:-1]:
                raise IPAError('unsafe path in IPA: %r' % name)
            target = os.path.join(dest, *parts)
            if os.path.commonpath([dest_real, os.path.realpath(os.path.dirname(target))]) != dest_real:
                raise IPAError('unsafe path in IPA: %r' % name)
            os.makedirs(os.path.dirname(target), exist_ok=True)
            mode = info.external_attr >> 16
            if stat.S_ISLNK(mode):
                link = archive.read(info).decode('utf-8', 'replace')
                # realpath, not normpath: a chain through an earlier symlink
                # (a -> ., b -> a/../../outside) must not escape lexically.
                resolved = os.path.realpath(os.path.join(os.path.dirname(target), link))
                if os.path.isabs(link) or \
                        os.path.commonpath([dest_real, resolved]) != dest_real:
                    # A link escaping the bundle cannot be sealed or installed
                    # reliably; keep it visible instead of silently following it.
                    raise IPAError('symlink escapes bundle: %s -> %s' % (name, link))
                if os.path.lexists(target):
                    os.unlink(target)
                os.symlink(link, target)
                continue
            if mode and not stat.S_ISREG(mode):
                raise IPAError('unsupported special file in IPA: %s' % name)
            if os.path.islink(target):
                os.unlink(target)
            flags = os.O_WRONLY | os.O_CREAT | os.O_TRUNC | getattr(os, 'O_NOFOLLOW', 0)
            with archive.open(info) as src, os.fdopen(os.open(target, flags, 0o666), 'wb') as out:
                shutil.copyfileobj(src, out)
            if mode:
                os.chmod(target, mode & 0o777)
    return dest


def find_app(extracted):
    """The single Payload/*.app in an extracted IPA."""
    payload = os.path.join(extracted, 'Payload')
    if os.path.islink(payload) or not os.path.isdir(payload):
        raise IPAError('IPA has no Payload/ directory')
    apps = []
    for d in sorted(os.listdir(payload)):
        if not d.endswith('.app'):
            continue
        if os.path.islink(os.path.join(payload, d)):
            raise IPAError('Payload/*.app is a symlink: %s' % d)
        if os.path.isdir(os.path.join(payload, d)):
            apps.append(d)
    if not apps:
        raise IPAError('IPA has no Payload/*.app bundle')
    if len(apps) > 1:
        raise IPAError('IPA has multiple app bundles: %s' % ', '.join(apps))
    return os.path.join(payload, apps[0])


def pack_ipa(extracted, output):
    """Zip an extracted tree back into an IPA, preserving exec bits/symlinks."""
    output = os.path.abspath(output)
    os.makedirs(os.path.dirname(output) or '.', exist_ok=True)
    tmp = output + '.tmp'
    with zipfile.ZipFile(tmp, 'w', zipfile.ZIP_DEFLATED) as archive:
        for dirpath, dirnames, filenames in os.walk(extracted):
            dirnames.sort()
            for name in sorted(dirnames + filenames):
                path = os.path.join(dirpath, name)
                arc = os.path.relpath(path, extracted)
                if os.path.islink(path):
                    info = zipfile.ZipInfo(arc)
                    info.create_system = 3
                    info.external_attr = (stat.S_IFLNK | 0o777) << 16
                    archive.writestr(info, os.readlink(path))
                elif os.path.isfile(path):
                    info = zipfile.ZipInfo(arc)
                    info.create_system = 3
                    info.external_attr = (stat.S_IFREG |
                                          (os.stat(path).st_mode & 0o777)) << 16
                    info.compress_type = zipfile.ZIP_DEFLATED
                    with open(path, 'rb') as f:
                        archive.writestr(info, f.read())
    os.replace(tmp, output)
    return output
