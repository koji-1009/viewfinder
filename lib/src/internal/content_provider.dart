import 'package:flutter/widgets.dart';
import 'package:viewfinder/src/internal/cover_resize_image.dart';

/// The provider that identifies [provider]'s photo: [provider] without
/// its [ResizeImage] or [CoverResizeImage] wrapper.
///
/// A resize changes only the wrapper — the gallery's decode-size policy
/// sizes one from the viewport, and apps size their own from the screen
/// — so a rotation or a window resize rebuilds with a different wrapper
/// around the same photo.
ImageProvider contentProvider(ImageProvider provider) => switch (provider) {
  ResizeImage(:final imageProvider) => imageProvider,
  CoverResizeImage(:final imageProvider) => imageProvider,
  _ => provider,
};
