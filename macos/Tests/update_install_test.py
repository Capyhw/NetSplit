"""Run the shipping installer in disposable directories; mock only OS launch/alerts/failure injection."""
import os
import pathlib
import shlex
import subprocess
import tempfile
import uuid

script = (pathlib.Path(__file__).parent.parent / 'Resources/install-update.sh').read_text()
for case in ('success', 'install_failure', 'launch_failure', 'changed_target', 'locked', 'parent_alive'):
    with tempfile.TemporaryDirectory(prefix="NetSplit update's test ") as temporary:
        root = pathlib.Path(temporary).resolve()
        target = root / '网卡 分流.app'
        target.mkdir()
        (target / 'version').write_text('old')
        work = root / ('.netsplit-update-' + str(uuid.uuid4()))
        work.mkdir()
        candidate = work / 'NetSplit.app'
        candidate.mkdir()
        (candidate / 'version').write_text('new')
        identity = subprocess.check_output(['/usr/bin/stat', '-f', '%d:%i:%m', str(target)], text=True).strip()
        launcher = root / 'launch-stub'
        launcher.write_text('#!/bin/bash\n' + ('exit 1\n' if case == 'launch_failure' else 'exit 0\n'))
        launcher.chmod(0o755)
        modified = script.replace('/usr/bin/open', shlex.quote(str(launcher))).replace('/usr/bin/osascript', '/usr/bin/true')
        if case == 'install_failure':
            mover = root / 'move-stub'
            mover.write_text('#!/bin/bash\n[[ "$1" == ' + shlex.quote(str(candidate)) + ' ]] && exit 1\nexec /bin/mv "$@"\n')
            mover.chmod(0o755)
            modified = modified.replace('/bin/mv', shlex.quote(str(mover)))
        if case == 'changed_target':
            identity = 'changed'
        if case == 'locked':
            (root / '.netsplit-install.lock').mkdir()
        if case == 'parent_alive':
            modified = modified.replace('i<120', 'i<2')
        helper = work / 'install-update.sh'
        helper.write_text(modified)
        pid = str(os.getpid()) if case == 'parent_alive' else '99999999'
        result = subprocess.run(['/bin/bash', str(helper), str(target), identity, pid], capture_output=True, timeout=10)
        assert result.returncode == (0 if case == 'success' else 1), (case, result.stderr)
        assert (target / 'version').read_text() == ('new' if case == 'success' else 'old'), case
        if case == 'success':
            assert (work / 'previous.app/version').read_text() == 'old'
        else:
            assert (work / 'failure').exists(), case
        if case != 'locked':
            assert not (root / '.netsplit-install.lock').exists(), case
print('6 installer transaction checks passed; no apps launched or network settings changed')
