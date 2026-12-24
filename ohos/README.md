# FlClash HarmonyOS Host

Copy `build-profile.template.json5` to `build-profile.json5` (gitignored) and configure signing in DevEco Studio, then run:

```powershell
.\tool\build_ohos.ps1 -SkipCore -OhosNdkHome <path-to-openharmony-native> -FlutterOhosBin <path-to-hm-flutter>
```

Keep `build-profile.json5`, `entry/libs/`, and `entry/src/main/resources/rawfile/flutter_assets/` uncommitted.
