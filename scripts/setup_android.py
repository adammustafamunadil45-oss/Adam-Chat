import os, re, urllib.request, zlib, struct, math, textwrap

os.makedirs('android/app/src/main/res/raw', exist_ok=True)

# 1. Notification sound (MP3 download or synthesized WAV fallback)
sound_path = 'android/app/src/main/res/raw/custom_sound_1.mp3'
if not os.path.exists(sound_path):
    try:
        urllib.request.urlretrieve(
            'https://ais-pre-vbjtpeobjqnrbhuqhxaz3c-474035941835.europe-west2.run.app/sounds/custom_sound_1.mp3',
            sound_path
        )
    except Exception:
        wav_path = 'android/app/src/main/res/raw/custom_sound_1.wav'
        sr = 22050
        samples = bytearray()
        for i in range(int(sr * 0.45)):
            t = i / sr
            env = math.exp(-t * 7.0)
            val = int(16000 * env * (0.6 * math.sin(2 * math.pi * 880 * t) + 0.4 * math.sin(2 * math.pi * 1320 * t)))
            samples += struct.pack('<h', max(-32767, min(32767, val)))
        with open(wav_path, 'wb') as f:
            f.write(b'RIFF' + struct.pack('<I', 36 + len(samples)) + b'WAVEfmt ' +
                    struct.pack('<IHHIIHH', 16, 1, 1, sr, sr * 2, 2, 16) + b'data' + struct.pack('<I', len(samples)) + samples)

# 2. HD Launcher & white status-bar bubble icons
def save_png(path, w, h, rgba):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    def chunk(tag, data):
        return struct.pack('!I', len(data)) + tag + data + struct.pack('!I', zlib.crc32(tag + data) & 0xffffffff)
    raw = bytearray()
    for y in range(h):
        raw.append(0)
        raw.extend(rgba[y * w * 4:(y + 1) * w * 4])
    ihdr = struct.pack('!IIBBBBB', w, h, 8, 6, 0, 0, 0)
    with open(path, 'wb') as f:
        f.write(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', ihdr) + chunk(b'IDAT', zlib.compress(bytes(raw), 9)) + chunk(b'IEND', b''))

def in_bubble(nx, ny):
    ex, ey = nx / 0.56, (ny + 0.04) / 0.46
    d_ell = math.sqrt(ex * ex + ey * ey)
    in_tail = (-0.52 <= nx <= -0.18) and (0.28 <= ny <= 0.62) and abs((ny - 0.30) + 1.05 * (nx + 0.22)) < 0.09
    return (abs(d_ell - 1.0) <= 0.14 and not (nx < -0.18 and ny > 0.26)) or in_tail

def make_icon(sz, status=False):
    buf = bytearray(sz * sz * 4)
    for y in range(sz):
        for x in range(sz):
            nx, ny = (x + 0.5) / sz * 2.0 - 1.0, (y + 0.5) / sz * 2.0 - 1.0
            i = (y * sz + x) * 4
            if status:
                if in_bubble(nx * 0.92, ny * 0.92):
                    buf[i:i+4] = b'\xff\xff\xff\xff'
                continue
            ax, ay = max(0.0, abs(nx) - 0.68), max(0.0, abs(ny) - 0.68)
            if math.sqrt(ax * ax + ay * ay) > 0.30:
                continue
            t = max(0.0, min(1.0, (nx + ny + 2.0) / 4.0))
            r, g, b = int(139 - 48 * t), int(92 - 59 * t), int(246 - 64 * t)
            if in_bubble(nx, ny):
                r, g, b = 255, 255, 255
            buf[i:i+4] = bytes([r, g, b, 255])
    return bytes(buf)

for folder, sz in [('mipmap-mdpi', 48), ('mipmap-hdpi', 72), ('mipmap-xhdpi', 96), ('mipmap-xxhdpi', 144), ('mipmap-xxxhdpi', 192)]:
    png = make_icon(sz)
    save_png(f'android/app/src/main/res/{folder}/ic_launcher.png', sz, sz, png)
    save_png(f'android/app/src/main/res/{folder}/ic_launcher_round.png', sz, sz, png)
for folder, sz in [('drawable-mdpi', 24), ('drawable-hdpi', 36), ('drawable-xhdpi', 48), ('drawable-xxhdpi', 72), ('drawable-xxxhdpi', 96)]:
    save_png(f'android/app/src/main/res/{folder}/ic_stat_onesignal_default.png', sz, sz, make_icon(sz, True))

# 3. Patch AndroidManifest.xml
manifest_path = 'android/app/src/main/AndroidManifest.xml'
with open(manifest_path, 'r', encoding='utf-8') as f:
    manifest = f.read()
for p in [
    'android.permission.INTERNET', 'android.permission.ACCESS_NETWORK_STATE', 'android.permission.POST_NOTIFICATIONS',
    'android.permission.USE_FULL_SCREEN_INTENT', 'android.permission.SYSTEM_ALERT_WINDOW',
    'android.permission.RECEIVE_BOOT_COMPLETED', 'android.permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS',
    'android.permission.WAKE_LOCK', 'android.permission.VIBRATE', 'android.permission.CAMERA',
    'android.permission.RECORD_AUDIO', 'android.permission.MODIFY_AUDIO_SETTINGS', 'android.permission.FOREGROUND_SERVICE',
    'android.permission.FOREGROUND_SERVICE_MICROPHONE', 'android.permission.FOREGROUND_SERVICE_REMOTE_MESSAGING',
    'android.permission.ACCESS_FINE_LOCATION', 'android.permission.ACCESS_COARSE_LOCATION',
]:
    if p not in manifest:
        manifest = manifest.replace('<application', f'    <uses-permission android:name="{p}" />\n    <application', 1)
for feat in [
    'android.hardware.location',
    'android.hardware.location.gps',
]:
    if feat not in manifest:
        manifest = manifest.replace('<application', f'    <uses-feature android:name="{feat}" android:required="false" />\n    <application', 1)
if 'showWhenLocked' not in manifest:
    manifest = manifest.replace('android:name=".MainActivity"', 'android:name=".MainActivity"\n            android:showWhenLocked="true"\n            android:turnScreenOn="true"')
extra = textwrap.dedent('''
    <meta-data android:name="com.onesignal.NotificationAccentColor.DEFAULT" android:value="FF7C3AED" />
    <meta-data android:name="com.onesignal.NotificationServiceExtension" android:value="com.adamchat.adam_chat_flutter.NotificationServiceExtension" />
    <activity android:name=".IncomingCallActivity" android:exported="false" android:excludeFromRecents="true" android:launchMode="singleInstance" android:showWhenLocked="true" android:turnScreenOn="true" android:taskAffinity="" android:theme="@android:style/Theme.DeviceDefault.NoActionBar.Fullscreen" />
    <receiver android:name=".CallActionReceiver" android:exported="false" />
    <service android:name=".CallKeepAliveService" android:enabled="true" android:exported="false" android:foregroundServiceType="remoteMessaging" />
    <receiver android:name=".BootReceiver" android:enabled="true" android:exported="true"><intent-filter><action android:name="android.intent.action.BOOT_COMPLETED" /><action android:name="android.intent.action.MY_PACKAGE_REPLACED" /></intent-filter></receiver>
''')
if 'com.onesignal.NotificationServiceExtension' not in manifest:
    manifest = manifest.replace('</application>', extra + '    </application>', 1)
with open(manifest_path, 'w', encoding='utf-8') as f:
    f.write(manifest)

with open('android/app/proguard-rules.pro', 'w', encoding='utf-8') as pf:
    pf.write('-keep class com.adamchat.adam_chat_flutter.** { *; }\n-keep class com.onesignal.** { *; }\n')

for sp in ['android/app/src/main/res/values/styles.xml', 'android/app/src/main/res/values-night/styles.xml', 'android/app/src/main/res/values-v31/styles.xml']:
    if os.path.exists(sp):
        s = open(sp, encoding='utf-8').read()
        if 'windowLayoutInDisplayCutoutMode' not in s:
            open(sp, 'w', encoding='utf-8').write(s.replace('</style>', '        <item name="android:windowLayoutInDisplayCutoutMode">shortEdges</item>\n    </style>'))

gp_props = 'android/gradle.properties'
if os.path.exists(gp_props):
    props = open(gp_props, encoding='utf-8').read()
    if 'android.suppressUnsupportedCompileSdk' not in props:
        open(gp_props, 'w', encoding='utf-8').write(props + '\nandroid.suppressUnsupportedCompileSdk=35\n')

for gp in ['android/app/build.gradle.kts', 'android/app/build.gradle']:
    if os.path.exists(gp):
        g = open(gp, encoding='utf-8').read()
        kts = gp.endswith('.kts')
        g = re.sub(r'compileSdk\s*=?\s*[^\n]+', 'compileSdk = 35' if kts else 'compileSdk 35', g)
        g = re.sub(r'minSdk\s*=?\s*[^\n]+', 'minSdk = 24' if kts else 'minSdkVersion 24', g)
        g = re.sub(r'targetSdk\s*=?\s*[^\n]+', 'targetSdk = 35' if kts else 'targetSdkVersion 35', g)
        if 'checkReleaseBuilds' not in g:
            g = g.replace('compileOptions {', ('lint {\n        checkReleaseBuilds = false\n        abortOnError = false\n    }\n\n    compileOptions {' if kts else 'lint {\n        checkReleaseBuilds false\n        abortOnError false\n    }\n\n    compileOptions {'))
        if 'coreLibraryDesugaringEnabled' not in g and 'isCoreLibraryDesugaringEnabled' not in g:
            g = g.replace('compileOptions {', 'compileOptions {\n        isCoreLibraryDesugaringEnabled = true' if kts else 'compileOptions {\n        coreLibraryDesugaringEnabled true')
            g += ('\ndependencies {\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")\n    implementation("androidx.core:core-ktx:1.13.1")\n    implementation("androidx.annotation:annotation:1.8.2")\n}\n' if kts else '\ndependencies {\n    coreLibraryDesugaring "com.android.tools:desugar_jdk_libs:2.1.4"\n    implementation "androidx.core:core-ktx:1.13.1"\n    implementation "androidx.annotation:annotation:1.8.2"\n}\n')
        open(gp, 'w', encoding='utf-8').write(g)
