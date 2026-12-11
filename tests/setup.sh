#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
python3 - <<'PY'
import os, pathlib, shutil, subprocess, tempfile

ROOT = pathlib.Path.cwd()
with tempfile.TemporaryDirectory(prefix='nvim setup tests ') as temp:
    base = pathlib.Path(temp)
    source = base / 'source'
    source.mkdir()
    for name in ['init.lua', 'lazy-lock.json', 'tools-lock.json', 'scripts/bootstrap.lua', 'setup.sh', '.gitignore']:
        dst = source / name
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(ROOT / name, dst)
    (source / 'scripts/setup-xlsx2csv.sh').write_text('''
set -eu
test -f init.lua
if [ ! -f .venv/xlsx2csv/installed ]; then
    mkdir -p .venv/xlsx2csv
    printf '%s\\n' "$PWD" > .venv/xlsx2csv/installed
fi
''')
    def git(*args, cwd=source):
        return subprocess.check_output(['git', *args], cwd=cwd, text=True, stderr=subprocess.DEVNULL).strip()
    git('init', '-b', 'main')
    git('add', '.')
    git('-c', 'user.name=Installer Test', '-c', 'user.email=test@example.invalid', 'commit', '-m', 'fixture')
    mock = base / 'bin'
    mock.mkdir()
    log = base / 'commands.log'
    dispatch = mock / 'dispatch'
    dispatch.write_text('''#!/usr/bin/env python3
import os, pathlib, signal, sys
name = pathlib.Path(sys.argv[0]).name
args = sys.argv[1:]
with open(os.environ['TEST_LOG'], 'a') as f: f.write(name+' '+repr(args)+'\\n')
if name == 'id': print(1000)
elif name == 'uname': print(os.environ.get('TEST_OS', 'Darwin'))
elif name == 'nvim':
    if args == ['--version']: print('NVIM v0.12.5')
    elif os.environ.get('FAIL_BOOTSTRAP'): sys.exit(1)
elif name == 'tree-sitter': print('tree-sitter 0.27.0')
elif name == 'git':
    if args[:1] == ['clone']:
        if os.environ.get('INTERRUPT_CLONE'):
            os.kill(os.getppid(), signal.SIGTERM)
            sys.exit(0)
        if os.environ.get('FAIL_CLONE'): sys.exit(1)
    real_git = os.environ['TEST_GIT']
    os.execv(real_git, [real_git, *args])
''')
    dispatch.chmod(0o755)
    for name in ['id', 'uname', 'nvim', 'tree-sitter', 'git', 'brew', 'xcode-select', 'sudo', 'rg', 'fd', 'fzf', 'lazygit', 'go', 'node', 'npm', 'cc', 'make', 'curl', 'tar', 'unzip']:
        (mock / name).symlink_to(dispatch)
    for name in ['bash', 'date', 'dirname', 'mkdir', 'mktemp', 'mv', 'python3', 'rm', 'sh']:
        (mock / name).symlink_to(shutil.which(name))
    public_url = 'https://github.com/baoqg9104/nvim.git'
    fork_url = 'https://github.com/example/nvim.git'
    url_mapping = 'url.' + str(source) + '.insteadOf'
    env = dict(os.environ, PATH=str(mock), TEST_LOG=str(log), TEST_GIT=shutil.which('git'),
               GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_NOSYSTEM='1', GIT_TERMINAL_PROMPT='0',
               GIT_CONFIG_COUNT='2', GIT_CONFIG_KEY_0=url_mapping, GIT_CONFIG_VALUE_0=public_url,
               GIT_CONFIG_KEY_1=url_mapping, GIT_CONFIG_VALUE_1=fork_url)
    assert shutil.which('gh', path=env['PATH']) is None
    def run(label, *, home=None, expected=0, extra=None, script=None, args=()):
        home = home or base / label
        home.mkdir(exist_ok=True)
        current = dict(env, HOME=str(home), XDG_CONFIG_HOME=str(home / 'config with spaces'))
        current.update(extra or {})
        result = subprocess.run(['bash', str(script or ROOT / 'setup.sh'), *args], env=current, text=True, capture_output=True)
        assert (result.returncode == 0) == (expected == 0), label+'\n'+result.stdout+result.stderr
        print('PASS:', label)
        return home, home / 'config with spaces/nvim'
    home, target = run('fresh macOS without GitHub CLI or credentials')
    assert git('config', '--get', 'remote.origin.url', cwd=target) == public_url
    installed_from = pathlib.Path((target / '.venv/xlsx2csv/installed').read_text().strip())
    assert installed_from.resolve() == target.resolve()
    _, fork = run('install a fork with --skip-deps', args=['--repo', 'example/nvim', '--skip-deps'])
    assert git('config', '--get', 'remote.origin.url', cwd=fork) == fork_url
    run('idempotent rerun', home=home)
    assert not list(target.parent.glob('nvim.backup.*'))
    (source / 'update').write_text('upstream')
    (source / 'setup.sh').write_text('# Updated installer fixture\n'+(source / 'setup.sh').read_text())
    git('add', 'update', 'setup.sh')
    git('-c', 'user.name=Installer Test', '-c', 'user.email=test@example.invalid', 'commit', '-m', 'upstream update')
    run('fast-forward self-update', home=home, script=target / 'setup.sh')
    assert (target / 'update').read_text() == 'upstream'
    (target / 'local change').write_text('preserve')
    run('dirty checkout refused', home=home, expected=1)
    assert (target / 'local change').read_text() == 'preserve'
    diverged_home, diverged = run('divergence fixture')
    (diverged / 'local commit').write_text('preserve')
    git('add', '.', cwd=diverged)
    git('-c', 'user.name=Installer Test', '-c', 'user.email=test@example.invalid', 'commit', '-m', 'local work', cwd=diverged)
    (source / 'update').write_text('new upstream')
    git('add', 'update')
    git('-c', 'user.name=Installer Test', '-c', 'user.email=test@example.invalid', 'commit', '-m', 'second upstream update')
    run('divergent history refused', home=diverged_home, expected=1)
    assert (diverged / 'local commit').read_text() == 'preserve'
    home2 = base / 'existing'
    original = home2 / 'config with spaces/nvim'
    original.mkdir(parents=True)
    (original / 'keep').write_text('original')
    run('backup existing directory', home=home2)
    assert next(original.parent.glob('nvim.backup.*/keep')).read_text() == 'original'
    local_home = base / 'local repository'
    local_repo = local_home / 'config with spaces/nvim'
    local_repo.mkdir(parents=True)
    git('init', '-b', 'main', cwd=local_repo)
    (local_repo / 'keep').write_text('local configuration')
    run('backup unrelated Git checkout without an origin', home=local_home)
    assert next(local_repo.parent.glob('nvim.backup.*/keep')).read_text() == 'local configuration'
    home3 = base / 'symlink'
    link = home3 / 'config with spaces/nvim'
    link.parent.mkdir(parents=True)
    link.symlink_to(original, target_is_directory=True)
    run('backup symlink', home=home3)
    assert next(link.parent.glob('nvim.backup.*')).is_symlink()
    home4 = base / 'rollback'
    original4 = home4 / 'config with spaces/nvim'
    original4.mkdir(parents=True)
    (original4 / 'keep').write_text('original')
    run('rollback failed bootstrap', home=home4, expected=1, extra={'FAIL_BOOTSTRAP':'1'})
    assert (original4 / 'keep').read_text() == 'original'
    assert list(original4.parent.glob('nvim.failed.*'))
    run('clone failure', expected=1, extra={'FAIL_CLONE':'1'})
    run('interrupted clone cleanup', expected=1, extra={'INTERRUPT_CLONE':'1'})
    run('unsupported OS', expected=1, extra={'TEST_OS':'FreeBSD'})
    release = base / 'os-release'
    release.write_text('ID=fedora\n')
    linux_script = base / 'setup-fedora.sh'
    linux_script.write_text((ROOT / 'setup.sh').read_text().replace('/etc/os-release', '"'+str(release)+'"'))
    run('Fedora package branch', script=linux_script, extra={'TEST_OS':'Linux'})
    commands = log.read_text()
    assert 'brew ' in commands and 'sudo ' in commands and 'dnf' in commands
    assert "'gh'" not in commands
    assert not list(base.glob('*/config with spaces/.nvim-setup.*'))
    print('All installer regression checks passed')
PY
