import 'package:flutter/widgets.dart';
import 'package:viewfinder/src/internal/colors.dart' as colors;

/// The selected thumbnail's border, shared by `ViewfinderThumbnails` and
/// `ViewfinderThumbnailTile` so their defaults cannot drift apart.
const Border defaultSelectedBorder = Border.fromBorderSide(
  BorderSide(color: colors.white, width: 2),
);

/// An unselected thumbnail's opacity; see [defaultSelectedBorder].
const double defaultUnselectedOpacity = 0.55;
