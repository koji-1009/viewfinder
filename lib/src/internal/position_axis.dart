import 'package:viewfinder/src/thumbnails.dart';

/// The axis a strip or bar on this edge lays out along.
extension PositionAxis on ViewfinderThumbnailPosition {
  /// True for the top and bottom edges, whose bars run horizontally.
  bool get runsHorizontally => switch (this) {
    .top || .bottom => true,
    .left || .right => false,
  };
}

/// Strip geometry for a strip that is not where the config says.
extension ThumbnailsCrossExtent on ViewfinderThumbnails {
  /// Strip thickness on its cross axis when the strip sits at
  /// [position]: tile size plus the padding stacked across the strip.
  /// Excludes any safe-area inset.
  double crossExtentAt(ViewfinderThumbnailPosition position) =>
      size +
      (position.runsHorizontally ? padding.vertical : padding.horizontal);
}
