"""Add entitlement hints to an ad-hoc IPA, without private keys or credentials."""
import pathlib
import plistlib
import sys

app = pathlib.Path(sys.argv[1])
with (app / 'Info.plist').open('rb') as stream:
    bundle = plistlib.load(stream)['CFBundleIdentifier']
widget = app / 'PlugIns' / 'LyricsDriveWidget.appex'
with (widget / 'Info.plist').open('rb') as stream:
    widget_id = plistlib.load(stream)['CFBundleIdentifier']
for name, identifier in [('app', bundle), ('widget', widget_id)]:
    with pathlib.Path(f'build/{name}-entitlements.plist').open('wb') as stream:
        plistlib.dump({'application-identifier': identifier, 'keychain-access-groups': [bundle], 'get-task-allow': True}, stream)
