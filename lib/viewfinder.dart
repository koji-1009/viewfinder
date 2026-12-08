/// viewfinder — a modern Flutter photo viewer.
///
/// Built on top of [PageView], [Hero], and [Image] — just the standard
/// Flutter widgets. Provides pinch / double-tap zoom, optional
/// drag-to-dismiss, a thumbnail strip, a page indicator, and
/// adjacent-page precache.
library;

import 'package:flutter/widgets.dart' show PageView, Hero, Image;

export 'package:viewfinder/src/chrome.dart';
export 'package:viewfinder/src/dismiss.dart';
export 'package:viewfinder/src/hero.dart';
// Variant subclasses are public-named within the package so internal
// renderers can pattern-match across files, but the names are not part
// of the published API (no verified external use case).
export 'package:viewfinder/src/image.dart'
    hide ViewfinderProviderImage, ViewfinderChildImage;
export 'package:viewfinder/src/initial_scale.dart';
export 'package:viewfinder/src/item.dart'
    hide ViewfinderImageItem, ViewfinderChildItem;
export 'package:viewfinder/src/keys.dart';
export 'package:viewfinder/src/page_indicator.dart';
export 'package:viewfinder/src/pan_boundary.dart';
export 'package:viewfinder/src/pan_gate.dart';
export 'package:viewfinder/src/thumbnail_bar.dart';
export 'package:viewfinder/src/thumbnail_strip.dart';
export 'package:viewfinder/src/thumbnail_tile.dart';
export 'package:viewfinder/src/thumbnails.dart';
export 'package:viewfinder/src/viewfinder.dart';
