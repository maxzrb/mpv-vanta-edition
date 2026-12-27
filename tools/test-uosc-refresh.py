"""真实 uosc 验证格式信息失效缓存及中文／emoji 搜索编辑。"""
import json
from pathlib import Path
import runpy
import shutil
import subprocess
import tempfile

from run_hidden import ensure_hidden_desktop
import time

ensure_hidden_desktop()
ROOT = Path(__file__).resolve().parents[1]
OUT = Path(tempfile.mkdtemp(prefix='uosc-refresh-', dir=ROOT / 'tmp'))
CONFIG = OUT / 'config'
(CONFIG / 'scripts').mkdir(parents=True)
(CONFIG / 'script-opts').mkdir()
shutil.copytree(ROOT / 'portable_config/scripts/uosc', CONFIG / 'scripts/uosc')
shutil.copytree(ROOT / 'portable_config/script-modules', CONFIG / 'script-modules')
for name in ['uosc.conf', 'uosc-themes.json']:
    shutil.copy2(ROOT / 'portable_config/script-opts' / name, CONFIG / 'script-opts' / name)
# 记录真实元素注册的观察器，在同一次事件循环内重放固定输入。
notify_input = (ROOT / 'tools/fate/samples/uosc-refresh.json').read_text(encoding='utf-8')
element = CONFIG / 'scripts/uosc/elements/Element.lua'
code = element.read_text(encoding='utf-8')
key = 'mp.observe_property(name, prop_type, callback)'
assert code.count(key) == 1
element.write_text(code.replace(key, """if self.id == 'media_info' then
        self.test_observers = self.test_observers or {}
        self.test_observers[name] = callback
    end
    """ + key), encoding='utf-8', newline='\n')
with (CONFIG / 'scripts/uosc/main.lua').open('a', encoding='utf-8', newline='\n') as stream:
    stream.write('''
mp.register_script_message('test-media-notify', function(input)
    local sample = require('mp.utils').parse_json(input)
    local element = Elements.media_info
    local observers = element.test_observers
    local original, visibility = request_render, element.get_visibility
    local requests, dirty = 0, {}
    request_render = function() requests = requests + 1 end
    element.get_visibility = function() return 0 end
    element:render()
    element.media_info_dirty = false
    for _, name in ipairs(sample.hidden) do observers[name](name, sample.hidden_values[name]) end
    local hidden = 'hidden requests=' .. requests .. ' dirty=' .. tostring(element.media_info_dirty)
    element.get_visibility = function() return 1 end
    element:render()
    requests = 0
    for _, name in ipairs(sample.hidden) do
        -- 两个码率都改变，网络从 2 MB/s 到 3 MB/s 后关闭，四次都影响可见内容。
        if sample.visible_values[name] ~= nil then observers[name](name, sample.visible_values[name]) end
    end
    local visible = 'visible live=' .. requests
    for _, params in ipairs(sample.metadata) do
        element.media_info_dirty = false
        observers['video-params']('video-params', params)
        dirty[#dirty + 1] = element.media_info_dirty and '1' or '0'
    end
    element.media_info_dirty = true
    request_render, element.get_visibility = original, visibility
    mp.set_property_native('user-data/uosc-notify-test', {hidden, visible, 'metadata dirty=' .. table.concat(dirty)})
end)
mp.register_script_message('test-media-cache', function(force)
    local element=Elements.media_info
    local original_get,original_visibility=mp.get_property,element.get_visibility
    local reads=0
    mp.get_property=function(name,...)
        if name=='video-codec' then reads=reads+1 end
        return original_get(name,...)
    end
    element.get_visibility=function() return 1 end
    if force=='yes' then element.media_info_dirty=true end
    for index=1,100 do element:render() end
    mp.get_property,element.get_visibility=original_get,original_visibility
    mp.set_property_native('user-data/uosc-refresh-test',{reads=reads,info=element.media_info})
end)
mp.register_script_message('test-poison-cache', function()
    Elements.media_info.media_info={video_present=true,video_codec='SENTINEL'}
    Elements.media_info.media_info_dirty=false
    mp.set_property_native('user-data/uosc-refresh-poisoned',true)
end)
mp.register_script_message('test-search-delete', function()
    local menu=Elements.menu
    menu.current.search.cursor=0
    menu:search_query_delete()
    mp.set_property_native('user-data/uosc-search-test',{query=menu.current.search.query,open=not menu.destroyed})
end)
''')
    stream.write((ROOT / 'tools/fate/samples/uosc-rates.lua').read_text(encoding='utf-8'))
# 隔离脚本选项并使用随包只读素材。显式重放不与自动起播争用。
logo = 'scripts/startup-format-logos.lua'
(CONFIG / logo).write_text((ROOT / 'portable_config' / logo).read_text(encoding='utf-8') + '\n' +
                           (ROOT / 'tools/fate/samples/startup-logo-updates.lua').read_text(encoding='utf-8'),
                           encoding='utf-8', newline='\n')
assets = ROOT / 'portable_config/script-assets/startup-format-logos/runtime'
(CONFIG / 'script-opts/startup_format_logos.conf').write_text(
    'enabled=no\nmode=none\nasset_dir=' + assets.as_posix() + '\n', encoding='utf-8', newline='\n')
# 在两个实际脚本中回放相同的动态元数据，检查有无额外布局和检测操作。
for name in ('thumbfast', 'mvc-3d'):
    script = Path('scripts', name + '.lua')
    original = (ROOT / 'portable_config' / script).read_text(encoding='utf-8')
    monitor = (ROOT / 'tools/fate/samples/video-refresh.lua').read_text(encoding='utf-8')
    prefix, suffix = monitor.split('-- 加载被测脚本\n')
    (CONFIG / script).write_text(prefix + original + '\n' + suffix, encoding='utf-8', newline='\n')
Player = runpy.run_path(str(ROOT / 'tools/validate-modernization.py'))['Player']
media = OUT / 'fixture.mp4'
subprocess.run([str(ROOT / 'runtimes/ffmpeg/ffmpeg.exe'), '-nostdin', '-v', 'error', '-f', 'lavfi',
                '-i', json.loads(notify_input)['fixture'], '-t', '8', '-c:v', 'libx264', '-preset', 'ultrafast',
                str(media)], cwd=OUT, timeout=30, check=True)
player = Player(['--config-dir=' + str(CONFIG), '--vo=gpu-next', '--gpu-api=d3d11', '--ao=null',
                 '--pause=yes', '--geometry=960x540', '--window-minimized=yes', str(media)], 'uosc-refresh')


def wait(predicate, label):
    deadline = time.monotonic() + 5
    while time.monotonic() < deadline:
        if predicate():
            return
        time.sleep(.03)
    raise AssertionError(label)


def sample(force=False):
    player.command('set_property', 'user-data/uosc-refresh-test', None)
    player.command('script-message-to', 'uosc', 'test-media-cache', 'yes' if force else 'no')
    wait(lambda: player.get('user-data/uosc-refresh-test') is not None, '媒体信息缓存')
    result = player.get('user-data/uosc-refresh-test')
    assert result['reads'] == 1 if force else result['reads'] <= 1, result
    assert result['info']['video_codec'] == 'AVC', result
    return result


try:
    player.wait_video()
    time.sleep(.2)
    player.command('script-message-to', 'uosc', 'test-media-notify', notify_input)
    wait(lambda: player.get('user-data/uosc-notify-test') is not None, '通知回放')
    events = player.get('user-data/uosc-notify-test')
    print(*events, sep='\n')
    assert events == (ROOT / 'tools/fate/ref/uosc-refresh').read_text(encoding='utf-8').splitlines(), events
    player.command('script-message-to', 'uosc', 'test-media-rates')
    wait(lambda: player.get('user-data/uosc-rates-test') is not None, '码率与网络速度刷新')
    rates = player.get('user-data/uosc-rates-test')
    print(*rates, sep='\n')
    player.command('script-message', 'test-video-refresh')
    results = []
    for script in ('thumbfast', 'mvc_3d'):
        path = 'user-data/video-refresh-' + script
        wait(lambda: player.get(path) is not None, path)
        results += player.get(path)
    print(*results, sep='\n')
    assert results == (ROOT / 'tools/fate/ref/video-refresh').read_text(encoding='utf-8').splitlines(), results
    assert rates == (ROOT / 'tools/fate/ref/uosc-rates').read_text(encoding='utf-8').splitlines(), rates
    player.command('script-message', 'test-logo-updates')
    wait(lambda: player.get('user-data/logo-updates-test') is not None, '起播徽标透明度回放')
    logo_events = player.get('user-data/logo-updates-test')
    print(*logo_events, sep='\n')
    assert logo_events == (ROOT / 'tools/fate/ref/startup-logo-updates').read_text(encoding='utf-8').splitlines(), logo_events
    assert player.get('user-data/startup-format-logos/visible') == 'no'
    first = sample(True)
    player.command('script-message-to', 'uosc', 'test-poison-cache')
    wait(lambda: player.get('user-data/uosc-refresh-poisoned') is True, '标记旧缓存')
    player.command('set_property', 'video-rotate', 90)
    time.sleep(.2)
    second = sample()
    player.command('set_property', 'user-data/uosc-refresh-poisoned', False)
    player.command('script-message-to', 'uosc', 'test-poison-cache')
    wait(lambda: player.get('user-data/uosc-refresh-poisoned') is True, '标记换片旧缓存')
    player.command('loadfile', str(media))
    player.wait_video()
    time.sleep(.2)
    third = sample()
    data = dict(type='search-edit-test', title='测试', search_style='palette',
                search_suggestion='中🙂A', search_keep_open_on_empty=True, items=[],
                on_search=['ignore'], search_debounce='submit')
    player.command('script-message-to', 'uosc', 'open-menu', json.dumps(data, ensure_ascii=False))
    wait(lambda: player.get('user-data/uosc/menu/type') == 'search-edit-test', '搜索框打开')
    for expected in ['🙂A', 'A', '']:
        player.command('set_property', 'user-data/uosc-search-test', None)
        player.command('script-message-to', 'uosc', 'test-search-delete')
        wait(lambda: player.get('user-data/uosc-search-test') is not None, 'Delete 字符')
        state = player.get('user-data/uosc-search-test')
        assert state == dict(query=expected, open=True), state
finally:
    player.close()
errors = [line for line in player.log.read_text(encoding='utf-8').splitlines()
          if '[e]' in line or '[f]' in line or 'Lua error' in line]
assert not errors, errors[:5]
(OUT / 'result.json').write_text(json.dumps(dict(samples=[first, second, third], errors=errors),
                                          ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
print('PASS 100次实际重绘只采集一次静态格式；旋转／重载后更新；中文和emoji整字符删除；空搜索框保持打开')
