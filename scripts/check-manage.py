#!/usr/bin/env python3
"""Exercise installer routing with mocked commands; never activate the host."""
from pathlib import Path
import json
import os
import shutil
import subprocess
import tempfile
import unittest

SCRIPT = Path(__file__).resolve().with_name('manage.sh')


class RoutingTests(unittest.TestCase):
    def run_manage(self, host, action, *, exists=True, pull_ok=True, setup_ok=True, desktop_markers=False):
        # These functions shadow only commands within this child Bash process.
        # The production script has no test-only host override or dry-run path.
        mocks = '''
repo='/tmp/dotfiles checkout'
is_android() { return ANDROID; }
is_nixos() { return NIXOS; }
is_omarchy() { return OMARCHY; }
require_host() { :; }
nixos_flake_exists() { return EXISTS; }
log() { printf '%s' "$1"; shift; printf ' <%s>' "$@"; printf '\\n'; }
nix() { log nix "$@"; [[ $NIX_CONFIG == *'extra-experimental-features = nix-command flakes'* ]]; }
nix-on-droid() { log nix-on-droid "$@"; }
git() { log git "$@"; return PULL; }
run_nixos() { log nixos "$@"; if [[ $1 == setup ]]; then return SETUP; fi; }
'''
        values = dict(ANDROID=int(host != 'android'), NIXOS=int(host != 'nixos' and not desktop_markers),
                      OMARCHY=int(host != 'omarchy' and not desktop_markers), EXISTS=int(not exists),
                      PULL=int(not pull_ok), SETUP=int(not setup_ok))
        for key, value in values.items():
            mocks = mocks.replace(key, str(value))
        return subprocess.run(['bash', '-c', 'source "$1"\n' + mocks + '\nmain "$2"',
                               'check-manage', str(SCRIPT), action],
                              text=True, capture_output=True)

    def test_omarchy_bootstraps_locked_home_manager(self):
        r = self.run_manage('omarchy', 'switch')
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(r.stdout.strip(), 'nix <run> <path:/tmp/dotfiles checkout#home-manager> <--> <switch> <--flake> <path:/tmp/dotfiles checkout#jeebis@omarchy>')

    def test_android_switch_never_runs_pc_manager(self):
        r = self.run_manage('android', 'switch')
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(r.stdout.strip(), 'nix-on-droid <switch> <--flake> <path:/tmp/dotfiles checkout#galaxy-tab-s11>')

    def test_android_wins_over_desktop_markers(self):
        r = self.run_manage('android', 'switch', desktop_markers=True)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertTrue(r.stdout.startswith('nix-on-droid '))
        self.assertNotIn('home-manager', r.stdout)

    def test_wrong_pc_user_is_rejected(self):
        shell = 'source "$1"; repo=/tmp/wrong-checkout; HOME=/home/jeebis; uname() { echo x86_64; }; id() { echo another-user; }; require_host omarchy'
        r = subprocess.run(['bash', '-c', shell, 'check-manage', str(SCRIPT)], text=True, capture_output=True)
        self.assertNotEqual(r.returncode, 0)
        self.assertIn('jeebis', r.stderr)

    def test_wrong_android_architecture_is_rejected(self):
        shell = 'source "$1"; uname() { echo x86_64; }; require_host android'
        r = subprocess.run(['bash', '-c', shell, 'check-manage', str(SCRIPT)], text=True, capture_output=True)
        self.assertNotEqual(r.returncode, 0)
        self.assertIn('aarch64', r.stderr)

    def test_android_build_does_not_activate(self):
        r = self.run_manage('android', 'build')
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(r.stdout.strip(), 'nix <build> <--impure> <path:/tmp/dotfiles checkout#nixOnDroidConfigurations.galaxy-tab-s11.activationPackage> <--no-link>')

    def test_nixos_first_switch_prepares_then_switches(self):
        r = self.run_manage('nixos', 'switch', exists=False)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(r.stdout.splitlines(), ['nixos <setup>', 'nixos <switch>'])

    def test_nixos_first_build_only_prepares_and_builds(self):
        r = self.run_manage('nixos', 'build', exists=False)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(r.stdout.splitlines(), ['nixos <setup>'])

    def test_existing_nixos_flake_is_not_replaced(self):
        r = self.run_manage('nixos', 'switch')
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(r.stdout.splitlines(), ['nixos <switch>'])

    def test_setup_failure_prevents_switch(self):
        r = self.run_manage('nixos', 'switch', exists=False, setup_ok=False)
        self.assertNotEqual(r.returncode, 0)
        self.assertEqual(r.stdout.splitlines(), ['nixos <setup>'])

    def test_sync_pulls_before_applying(self):
        r = self.run_manage('android', 'sync')
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(r.stdout.splitlines(), ['git <-C> </tmp/dotfiles checkout> <pull> <--ff-only>', 'nix-on-droid <switch> <--flake> <path:/tmp/dotfiles checkout#galaxy-tab-s11>'])

    def test_pull_failure_prevents_activation(self):
        r = self.run_manage('android', 'sync', pull_ok=False)
        self.assertNotEqual(r.returncode, 0)
        self.assertEqual(len(r.stdout.splitlines()), 1)
        self.assertTrue(r.stdout.startswith('git '))

    def test_unknown_os_fails_before_any_command(self):
        r = self.run_manage('unknown', 'switch')
        self.assertNotEqual(r.returncode, 0)
        self.assertEqual(r.stdout, '')

    def test_setup_is_nixos_only(self):
        r = self.run_manage('android', 'setup')
        self.assertNotEqual(r.returncode, 0)
        self.assertEqual(r.stdout, '')

    def test_host_is_read_only(self):
        r = self.run_manage('android', 'host')
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(r.stdout.strip(), 'android')

    def test_unknown_action_is_rejected(self):
        r = self.run_manage('omarchy', 'bogus')
        self.assertNotEqual(r.returncode, 0)
        self.assertEqual(r.stdout, '')


class NixOSInvocationTests(unittest.TestCase):

    @unittest.skipUnless(shutil.which('nix'), 'requires Nix flakes')
    def test_dotfiles_git_input_and_host_lock(self):
        script = SCRIPT.with_name('nixos.sh').read_text()
        prepare = script[script.index('dotfiles_git_url() {'):script.index('# Tide can report')]
        resolve = script[script.index('resolve_dotfiles() {'):script.index('snapshot_checkout() {')]
        for existing in (True, False):
            with self.subTest(existing=existing), tempfile.TemporaryDirectory() as tmp:
                state = Path(tmp)
                repo = state / ('repo' if existing else 'repo copy')
                work = state / 'host'
                work.mkdir()
                env = {'HOME': tmp, 'PATH': os.environ['PATH'], 'GIT_CONFIG_NOSYSTEM': '1',
                       'NIX_REMOTE': f'local?root={state}/store'}
                def git(*args):
                    return subprocess.check_output(['git', '-C', repo, *args], env=env, text=True).strip()

                repo.mkdir()
                git('init', '-q', '-b', 'develop')
                (repo / 'flake.nix').write_text('''{
                  outputs = {self}: {
                    value = builtins.readFile ./value;
                    files = builtins.attrNames (builtins.readDir ./.);
                  };
                }''')
                (repo / 'flake.lock').write_text('{"nodes":{"root":{}},"root":"root","version":7}')
                (repo / 'value').write_text('committed')
                git('add', 'flake.nix', 'flake.lock', 'value')
                git('-c', 'user.name=Test', '-c', 'user.email=test@example.invalid', 'commit', '-qm', 'seed')
                head = git('rev-parse', 'HEAD')
                (repo / '.codex-attachments').mkdir()
                (repo / '.codex-attachments/test').write_text('private')
                (repo / 'untracked').write_text('private')
                original = f'path:{repo}' if existing else f'git+{repo.as_uri()}'
                (work / 'flake.nix').write_text('''{
                  inputs.dotfiles.url = "''' + original + '''";
                  outputs = {dotfiles, ...}: {
                    result = { inherit (dotfiles) value files; };
                  };
                }''')
                # Evaluate only fixture data. No rebuild, system configuration or privileged command.
                for dirty in (False, True):
                    if dirty:
                        (repo / 'value').write_text('edited')
                        (repo / 'staged').touch()
                        git('add', 'staged')
                    run = subprocess.run(['bash', '-euo', 'pipefail', '-c', '''
                        repo=$1; state=$2; work=$state/host
                        nix() { command nix --offline "$@"; }
                        ''' + prepare + resolve + '''
                        nix --extra-experimental-features 'nix-command flakes' eval --json \
                            --override-input dotfiles "$build_dotfiles" "path:$work#result"
                    ''', 'fixture', repo, state], env=env, text=True, capture_output=True)
                    self.assertEqual(run.returncode, 0, run.stderr)
                    data = json.loads(run.stdout)
                    self.assertEqual(data['value'], 'edited' if dirty else 'committed')
                    self.assertEqual(sorted(data['files']), ['flake.lock', 'flake.nix'] +
                                     (['staged'] if dirty else []) + ['value'])
                    dotfiles = json.loads((work / 'flake.lock').read_text())['nodes']['dotfiles']
                    self.assertEqual(dotfiles['original'], {'type': 'path', 'path': str(repo)}
                                     if existing else {'type': 'git', 'url': repo.as_uri()})
                    self.assertEqual(dotfiles['locked']['type'], 'git')
                    self.assertEqual(dotfiles['locked']['rev'], head)
                    self.assertEqual(dotfiles['locked']['url'], repo.as_uri())

    def test_local_snapshot_skips_only_untracked_build_outputs(self):
        script = SCRIPT.with_name('nixos.sh').read_text()
        snapshot = script[script.index('snapshot_checkout() {'):script.index('mejiro_override=()')]
        with tempfile.TemporaryDirectory() as tmp:
            src = Path(tmp) / 'local checkout'
            dest = Path(tmp) / 'snapshot'
            subprocess.run(['git', 'init', '-q', src], check=True)
            (src / 'ui/slint/target').mkdir(parents=True)
            (src / 'tracked.o').write_text('tracked')
            subprocess.run(['git', 'add', '-f', 'tracked.o'], cwd=src, check=True)
            (src / 'tracked.o').write_text('edited')
            (src / 'local font.ttf').write_text('untracked')
            (src / 'ui/slint/target/cache').write_text('generated')
            (src / 'a.o').write_text('generated')
            subprocess.run(['bash', '-euo', 'pipefail', '-c',
                            snapshot + '\nsnapshot_checkout "$1" "$2"',
                            'check-snapshot', src, dest], check=True)
            self.assertEqual((dest / 'tracked.o').read_text(), 'edited')
            self.assertEqual((dest / 'local font.ttf').read_text(), 'untracked')
            self.assertFalse((dest / 'ui/slint/target').exists())
            self.assertFalse((dest / 'a.o').exists())

    def run_commands(self, action, update_ok=True):
        # Exercise the real invocation tail, shadowing sudo to avoid host writes.
        script = SCRIPT.with_name('nixos.sh').read_text()
        tail = script[script.index('state=$(mktemp -d)'):]
        mocks = r'''
set -e
mktemp() { echo /tmp/mock-nixos; }
export HOME=/tmp/mock-nixos XDG_CONFIG_HOME=/tmp/mock-nixos/config
repo=/tmp/mock-repo
dotfiles_git=git+file:///tmp/mock-repo
git() { if [[ $3 == rev-parse ]]; then echo COMMIT; fi; }
mv() { :; }
mkdir() { :; }
systemctl() { echo 8G; }
cp() { :; }
chmod() { :; }
rm() { :; }
log() { printf '%s' "$1"; shift; printf ' <%s>' "$@"; printf '\n'; }
nix() { log nix "$@"; return UPDATE; }
validate_terminal() { :; }
nixos-rebuild() { log nixos-rebuild "$@"; }
sudo() { log sudo "$@"; }
'''
        mocks = mocks.replace('UPDATE', '0' if update_ok else '1')
        return subprocess.run(['bash', '-c', mocks + '\naction="$1"\n' + tail,
                               'check-nixos', action], text=True, capture_output=True)

    def test_first_build_uses_supported_nix_option(self):
        result = self.run_commands('build')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.splitlines()[-2],
                         'nixos-rebuild <build> <--sudo> <--flake> <path:/tmp/mock-nixos/nixos#jeebis> '
                         '<--override-input> <dotfiles> <git+file:///tmp/mock-repo?rev=COMMIT> '
                         '<--max-jobs> <1> <--cores> <2> <--option> <experimental-features> <nix-command flakes>')

    def test_switch_uses_supported_nix_option(self):
        result = self.run_commands('switch')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('nixos-rebuild <switch>', result.stdout)
        self.assertIn('<--option> <experimental-features> <nix-command flakes>', result.stdout)

    def test_failed_input_refresh_prevents_rebuild(self):
        result = self.run_commands('switch', update_ok=False)
        self.assertNotEqual(result.returncode, 0)
        self.assertNotIn('nixos-rebuild', result.stdout)


if __name__ == '__main__':
    unittest.main()
