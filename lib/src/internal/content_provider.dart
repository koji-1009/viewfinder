import 'package:flutter/widgets.dart';

/// The provider that identifies [provider]'s photo: [provider] without
/// its [ResizeImage] wrapper.
///
/// A resize changes only the wrapper — the gallery's decode-size policy
/// sizes one from the viewport, and apps size their own from the screen
/// — so a rotation or a window resize rebuilds with a different wrapper
/// around the same photo.
ImageProvider contentProvider(ImageProvider provider) =>
    provider is ResizeImage ? provider.imageProvider : provider;
