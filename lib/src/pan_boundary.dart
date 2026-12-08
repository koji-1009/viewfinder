/// What bounds a zoomed photo's pan in an image-backed viewer: the edges
/// it stops at, springs back to, and hands a page swipe over at.
///
/// A `contain` fit letterboxes a photo whose aspect ratio differs from
/// the viewport's; the two values differ only there. With a `cover` fit,
/// or a photo of the viewport's aspect ratio, the photo fills the
/// viewport and both behave the same. A `ViewfinderImage.child` viewer
/// always pans within the viewport, since the extent of its content is
/// unknown.
enum ViewfinderPanBoundary {
  /// The photo as painted (default). Zoomed in, it pans until its own
  /// edge meets the viewport's and stays centred along an axis it does
  /// not fill, so the letterbox never pans into view; a page swipe takes
  /// over as soon as the photo's edge is reached, as in platform photo
  /// viewers. The pan follows what is painted: a `thumbImage` bounds it
  /// until the photo's first frame. Where no decoded frame is on top —
  /// loading without a thumb, an `errorBuilder` widget in the photo's
  /// place, or on the web a photo shown through an HTML element — the
  /// viewport bounds the pan.
  image,

  /// The viewport-sized canvas the photo is fitted into, letterbox
  /// included: zoomed in, the letterbox scales with the photo and pans
  /// into view, and a page swipe takes over only at the canvas's edge.
  /// Earlier releases always behaved this way.
  viewport,
}
