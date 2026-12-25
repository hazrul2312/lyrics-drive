"""Validate the built bundle structure; never handles credentials."""
import argparse
import pathlib
import plistlib

parser = argparse.ArgumentParser()
parser.add_argument('--app', required=True)
args = parser.parse_args()
app = pathlib.Path(args.app)
with (app / 'Info.plist').open('rb') as stream:
    info = plistlib.load(stream)
widget = app / 'PlugIns' / 'LyricsDriveWidget.appex'
with (widget / 'Info.plist').open('rb') as stream:
    extension = plistlib.load(stream)
assert info['NSSupportsLiveActivities'] is True
assert 'location' in info['UIBackgroundModes']
assert 'fetch' in info['UIBackgroundModes']
assert 'io.github.lyricsdrive.prepare' in info['BGTaskSchedulerPermittedIdentifiers']
assert extension['NSExtension']['NSExtensionPointIdentifier'] == 'com.apple.widgetkit-extension'
assert extension['CFBundleIdentifier'].startswith(info['CFBundleIdentifier'] + '.')
assert info['SharedKeychainGroup'] == extension['SharedKeychainGroup']
assert any('lyricscarplay' in item.get('CFBundleURLSchemes', []) for item in info['CFBundleURLTypes'])
for bundle, metadata in [(app, info), (widget, extension)]:
    assert (bundle / metadata['CFBundleExecutable']).is_file(), 'Missing executable'
print('Bundle structure, Live Activity, widget, URL callback, shared keychain: OK')
