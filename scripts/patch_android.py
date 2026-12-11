import os, re
# ---- Manifest ----
mp = 'android/app/src/main/AndroidManifest.xml'
m = open(mp, encoding='utf-8').read()
extra = '''    <uses-permission android:name="android.permission.INTERNET"/>
    <uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>
    <uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED"/>
    <uses-permission android:name="android.permission.VIBRATE"/>
    <queries>
        <intent><action android:name="android.intent.action.VIEW"/><data android:scheme="https"/></intent>
        <intent><action android:name="android.intent.action.VIEW"/><data android:scheme="tel"/></intent>
    </queries>
'''
m = m.replace('<application', extra + '    <application', 1)
m = re.sub(r'android:label="[^"]*"', 'android:label="كيك وهدايا نور الهدى"', m, 1)
recv = '''        <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver" />
        <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED"/>
                <action android:name="android.intent.action.MY_PACKAGE_REPLACED"/>
                <action android:name="android.intent.action.QUICKBOOT_POWERON"/>
                <action android:name="com.htc.intent.action.QUICKBOOT_POWERON"/>
            </intent-filter>
        </receiver>
    '''
m = m.replace('</application>', recv + '</application>', 1)
open(mp, 'w', encoding='utf-8').write(m)
# ---- Gradle: core library desugaring ----
for name in ('android/app/build.gradle.kts', 'android/app/build.gradle'):
    if not os.path.exists(name):
        continue
    g = open(name, encoding='utf-8').read()
    g = re.sub(r'(minSdk(?:Version)?\s*=?\s*)flutter\.minSdkVersion', r'\g<1>23', g)
    if name.endswith('.kts'):
        g = re.sub(r'^android\s*\{', 'android {\n    lint {\n        checkReleaseBuilds = false\n        abortOnError = false\n    }', g, count=1, flags=re.M)
        g = g.replace('compileOptions {', 'compileOptions {\n        isCoreLibraryDesugaringEnabled = true', 1)
        g += '\ndependencies {\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")\n}\n'
    else:
        g = re.sub(r'^android\s*\{', 'android {\n    lint {\n        checkReleaseBuilds false\n        abortOnError false\n    }', g, count=1, flags=re.M)
        g = g.replace('compileOptions {', 'compileOptions {\n        coreLibraryDesugaringEnabled true', 1)
        g += "\ndependencies {\n    coreLibraryDesugaring 'com.android.tools:desugar_jdk_libs:2.1.4'\n}\n"
    open(name, 'w', encoding='utf-8').write(g)
# ---- R8: keep notification classes (fixes "Missing type parameter") ----
with open('android/app/proguard-rules.pro', 'a', encoding='utf-8') as f:
    f.write('\n-keepattributes Signature\n-keep class com.dexterous.** { *; }\n-keep class com.google.gson.reflect.TypeToken { *; }\n-keep class * extends com.google.gson.reflect.TypeToken\n')
print('patched')
