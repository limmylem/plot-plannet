# Changes from the official download

Voxel Tools for Godot 1.7, GDExtension version (`v1.7x`), with these changes:

- Android, iOS and Linux arm64 libraries removed, because the game doesn't ship there.
- The two Mac libraries are plain `.dylib` files instead of files inside `.framework` folders, and
  `voxel.gdextension` points at them. Godot 4.7 doesn't sign the original names when exporting, and
  a Mac won't load an unsigned library. Repeat this when updating the add-on.
