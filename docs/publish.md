# Android development and publishing

The source project can be opened directly in Godot 4.4.1 or later, including the Android editor. The embedded NPC model is included in the project.

The repository's **Test and build Android** workflow runs on pushes to main and can be launched manually. After a successful run, download the LostKingdom-Android-debug artifact from the Actions run, extract its APK, and install it on an ARM64 Android test phone. The debug APK is not a Play Store release.

For local Android export, install matching Godot export templates, configure the Android SDK and JDK, and run:

```sh
mkdir -p build
godot --headless --path . --export-debug Android build/LostKingdom.apk
```

Keep signing keys and personal access tokens out of source control. Release signing and Play Store distribution are separate later milestones.
