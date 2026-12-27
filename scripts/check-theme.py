#!/usr/bin/env python3
"""Exercise real rendering/publication with isolated HOME and mocked desktop IPC."""
import configparser
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import tomllib

REPO = Path(__file__).resolve().parents[1]
if not (REPO / 'packages/desktop/desktopctl.py').exists():
    raise RuntimeError('Could not locate the repository root from this script path')
sys.dont_write_bytecode = True
sys.path.insert(0, str(REPO/'packages/desktop'))
from theme_assets import contrast

with tempfile.TemporaryDirectory(prefix='jeebis-theme-test-') as folder:
    root=Path(folder); bin=root/'bin'; bin.mkdir()
    runner=bin/'mock'
    runner.write_text('''#!/usr/bin/env python3
import os,sys,json,pathlib,shutil
p=pathlib.Path(os.environ['HOME']);name=pathlib.Path(sys.argv[0]).name;a=sys.argv[1:]
with (p/'calls').open('a') as f:f.write(json.dumps([name,*a])+'\\n')
if name=='quickshell' and a[:1]==['-p']:
 menu=json.loads(os.environ['JEEBIS_THEME_MENU'])
 result=pathlib.Path(menu['result'])
 assert result.is_absolute() and not result.exists() and result.parent.stat().st_mode & 0o077 == 0
 (p/'menu.json').write_text(json.dumps(menu))
 print('Quickshell startup log')
 choice=os.environ.get('MOCK_THEME_CHOICE')
 if choice=='link':result.symlink_to(p/'menu.json')
 elif choice is not None:result.write_text(choice)
 sys.exit(int(os.environ.get('MOCK_THEME_EXIT',0)))
if name=='omarchy':
 current=p/'.local/state/omarchy/current';current.mkdir(parents=True,exist_ok=True)
 if a[:2]==['theme','set']:
  theme=current/'theme';theme.mkdir(exist_ok=True)
  shutil.copy(pathlib.Path(os.environ['THEMES'])/(a[2]+'.toml'),theme/'colors.toml')
  (current/'theme.name').write_text(a[2])
 if a[:3]==['theme','bg','set']:
  (current/'background').unlink(missing_ok=True);(current/'background').symlink_to(a[3])
''');runner.chmod(0o755)
    for name in ['omarchy','omarchy-shell','quickshell','hyprctl','bat','systemctl']:(bin/name).symlink_to(runner)
    resolver=bin/'jeebis-theme-colors';resolver.write_text('#!/bin/sh\nexec bash '+str(REPO/'packages/desktop/theme-colors.sh')+' "$@"\n');resolver.chmod(0o755)
    templates=REPO/'files/desktop/templates'
    for backend in ['omarchy','nixos']:
        home=root/backend;home.mkdir();public=home/'public';public.mkdir()
        env=os.environ|{'HOME':str(home),'XDG_STATE_HOME':str(home/'.local/state'),
            'XDG_CONFIG_HOME':str(home/'.config'),'PATH':str(bin)+':'+os.environ['PATH'],
            'THEMES':str(REPO/'files/desktop/themes'),'PYTHONDONTWRITEBYTECODE':'1'}
        presets=json.loads((REPO/'files/desktop/presets.json').read_text())
        presets[0]['lockWallpaper']='kanagawa.jpg'
        cfg={'backend':backend,'shell':'tide','themes':env['THEMES'],'backgrounds':str(REPO/'files/desktop/backgrounds'),
            'commands':{'systemctl':str(bin/'systemctl'),'quickshell':str(bin/'quickshell')},
            'presets':presets,'templates':str(templates),'renderer':str(REPO/'packages/desktop/render-theme.sh'),
            'runtime':'/unused','loginAssets':str(public) if backend=='nixos' else None}
        config=home/'config.json';config.write_text(json.dumps(cfg))
        def run(*args, success=True):
            result=subprocess.run(['python3',str(REPO/'packages/desktop/desktopctl.py'),'--config',str(config),*args],env=env,text=True,capture_output=True)
            assert (result.returncode==0)==success,(args,result.stdout,result.stderr)
            return result
        for preset in presets:
            run('theme','set',preset['name'])
            current=home/'.local/state/jeebis-theme/current'
            data=json.loads((current/'preset.json').read_text());assert data['name']==preset['name']
            palette=tomllib.loads((Path(env['THEMES'])/(preset['palette']+'.toml')).read_text())
            tide=json.loads((current/'tide-colors.json').read_text())
            assert tide['accent']==palette['accent']
            ansi=json.loads((current/'herdr-theme.json').read_text())['ansi']
            assert tide['spectrum']==[ansi[i] for i in (1,3,2,6,4,5)]
            for fill,ink in [('accent','onAccent'), ('buttonFill','onButtonFill')]:
                assert contrast(tide[fill],tide[ink]) >= 4.5,(preset['name'],fill,ink)
            for surface in ('panel','module','moduleHover'):
                for label in ('success','warning','danger','error'):
                    assert contrast(tide[label],tide[surface]) >= 4.5,(preset['name'],surface,label)
            assert tide['compactLock']==(palette.get('compact_lock')=='true')
            for surface in ('panel','module'):
                for label in ('textPrimary','textSecondary'):
                    assert contrast(tide[label],tide[surface]) >= 4.5,(preset['name'],surface,label)
            if 'cursor' in palette:
                assert json.loads((current/'herdr-theme.json').read_text())['cursor']==palette['cursor']
            lock=REPO/'files/desktop/backgrounds'/preset['lockWallpaper']
            assert (current/'lock-wallpaper').read_bytes()==lock.read_bytes()
            css=(current/'gtk.css').read_text();assert '{{' not in css and '@define-color' in css
            qt=configparser.ConfigParser();qt.read(current/'qt.colors')
            assert len(qt['ColorScheme']['active_colors'].split(','))==22
            assert all(len(x.strip())==9 for x in qt['ColorScheme']['active_colors'].split(','))
            if backend=='nixos':
                assert (public/'current/lock-wallpaper').read_bytes()==lock.read_bytes()
                sddm=configparser.ConfigParser();sddm.read(public/'current/sddm.conf')
                assert sddm['General']['Background']=='Backgrounds/jeebis'
                assert sddm['General']['BackgroundColor'] in css
                assert sddm['General']['Tide_accent']==tide['accent']
                assert sddm['General'].getboolean('Tide_compactLock')==tide['compactLock']
        run('theme','set','tokyonight')
        current=home/'.local/state/jeebis-theme/current'
        menu_command=[str(bin/'quickshell'),'-p',str(REPO/'packages/desktop/theme-menu')]
        calls=(home/'calls').read_text()
        for action in ('pick','menu'):
            plan=json.loads(run('--plan','theme',action).stdout)
            assert plan=={'backend':backend,'argv':menu_command}
        assert (home/'calls').read_text()==calls
        def read_menu():
            menu=json.loads((home/'menu.json').read_text())
            assert not Path(menu['result']).parent.exists(),'picker directory was not removed'
            return menu
        env['MOCK_THEME_CHOICE']='afterglow\n'
        assert run('theme','pick').stdout=='afterglow\n'
        assert run('theme','current').stdout.strip()=='tokyonight'
        menu=read_menu()
        assert menu['pick'] is True and menu['current']=='tokyonight'
        assert [item['name'] for item in menu['items']]==[preset['name'] for preset in presets]
        titles={'afterglow':'余光','amane':'雨音','hakuji':'白磁','ember':'残火','shinsui':'深翠',
                'tokyonight':'Tokyo Night','kanagawa':'Kanagawa','catppuccin':'Catppuccin'}
        for item,preset in zip(menu['items'],presets,strict=True):
            palette=tomllib.loads((Path(env['THEMES'])/(preset['palette']+'.toml')).read_text())
            assert item['title']==titles.get(item['name'],item['name'].title())
            assert item['image']==(Path(cfg['backgrounds'])/preset['wallpaper']).resolve().as_uri()
            assert all(item[key]==palette[key] for key in ('background','foreground','accent'))
            assert item['colors']==[palette[key] for key in ('red','yellow','green','cyan','blue','magenta')]
        assert run('theme','menu').stdout==''
        assert read_menu()['pick'] is False and run('theme','current').stdout.strip()=='afterglow'
        assert json.loads((current/'preset.json').read_text())['name']=='afterglow'
        del env['MOCK_THEME_CHOICE']
        assert run('theme','menu').stdout==''
        assert read_menu()['current']=='afterglow'
        for choice in ('../kanagawa','kanagawa\nember','link',''):
            env['MOCK_THEME_CHOICE']=choice
            assert run('theme','menu',success=False).stdout==''
            read_menu()
        env['MOCK_THEME_CHOICE']='kanagawa'
        env['MOCK_THEME_EXIT']='9'
        assert run('theme','menu',success=False).stdout==''
        read_menu()
        del env['MOCK_THEME_EXIT']
        assert run('theme','current').stdout.strip()=='afterglow'
        run('theme','set','tokyonight')
        before=(current/'lock-wallpaper').read_bytes()
        run('wallpaper','set',str(REPO/'files/desktop/backgrounds/catppuccin.png'))
        assert (current/'lock-wallpaper').read_bytes()==before,'home-only change altered lock wallpaper'
        # Missing or animated lock image must fail before any desktop side effects.
        calls=(home/'calls').read_text()
        cfg['presets'][0]['lockWallpaper']='missing.png';config.write_text(json.dumps(cfg))
        run('theme','set','tokyonight',success=False)
        assert (home/'calls').read_text()==calls
        env['MOCK_THEME_CHOICE']='tokyonight'
        assert run('theme','pick',success=False).stdout==''
        assert all(i['name']!='tokyonight' for i in read_menu()['items'])
        cfg['presets'][0]['lockWallpaper']='kanagawa.jpg'
        video=home/'movie.mp4';video.write_bytes(b'fixture; IPC playback is mocked')
        cfg['presets'][0]['wallpaper']=str(video);config.write_text(json.dumps(cfg))
        assert run('theme','pick').stdout=='tokyonight\n'
        assert read_menu()['items'][0]['image']==(Path(cfg['backgrounds'])/'kanagawa.jpg').resolve().as_uri()
        run('theme','set','tokyonight')
        background=home/'.local/state'/('omarchy' if backend=='omarchy' else 'jeebis-desktop')/'current/home-background'
        assert background.resolve()==video
        assert json.loads((home/'calls').read_text().splitlines()[-1])==['systemctl','--user','restart','jeebis-wallpaper.service']
        assert (current/'lock-wallpaper').read_bytes()==before
        gif=home/'animation.gif';gif.write_bytes(b'fixture')
        cfg['presets'][0]['wallpaper']=str(gif);config.write_text(json.dumps(cfg));run('theme','set','tokyonight')
        assert background.resolve()==gif
        assert json.loads((home/'calls').read_text().splitlines()[-1])==['systemctl','--user','restart','jeebis-wallpaper.service']
        run('theme','refresh')
        assert (current/'lock-wallpaper').read_bytes()==before
        assert len(list((current.parent).glob('.appearance-*')))<=2
        print(f'{backend}: {len(presets)} palettes, graphical menu, cancellation, validated selection, contrast, independent home/lock, public login assets, fail-before-change, video/GIF routing, refresh: PASS')
