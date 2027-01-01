"""Run the embedded installer against isolated package-manager stubs."""
from pathlib import Path
import subprocess
import tempfile
import textwrap

source = (Path(__file__).resolve().parents[1] / 'LxinWrtApp/RouterSSH.swift').read_text()
command = textwrap.dedent(source.split('try await run("""')[1].split('"""')[0])
with tempfile.TemporaryDirectory() as directory:
    root = Path(directory)
    command = command.replace('/etc/', './etc/')
    (root / 'etc/init.d').mkdir(parents=True)
    (root / 'etc/openwrt_release').touch()
    def stub(name, script):
        file = root / name
        file.write_text('#!/bin/sh\n' + script + '\n')
        file.chmod(0o700)
    stub('id', 'echo "$TEST_UID"')
    stub('etc/init.d/uhttpd', 'echo "$1" >> calls')
    for manager, action in [('apk','add'), ('opkg','install')]:
        stub(manager, 'echo "$*" >> calls; [ "$1" != "$FAIL" ]')
        for uid, fail, expected in [
            ('1', '', []), ('0','update',['update']),
            ('0',action,['update', action + ' luci-ssl']),
            ('0','',['update', action + ' luci-ssl', 'enable', 'restart'])
        ]:
            (root / 'calls').write_text('')
            proc = subprocess.run(['/bin/sh', '-c', command], cwd=root, text=True,
                                  capture_output=True, env={'PATH': directory, 'TEST_UID':uid, 'FAIL':fail})
            assert (root / 'calls').read_text().splitlines() == expected
            assert ('LX_INSTALL_OK' in proc.stdout) == (len(expected) == 4)
        (root / manager).unlink()
print('8 installer cases passed')
