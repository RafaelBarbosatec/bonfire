import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:bonfire/bonfire.dart';
import 'package:bonfire/util/controlled_update_animation.dart';

class TileComponent extends GameComponent with WithAssetsLoader {
  final String? tileClass;
  String id = '';
  Sprite? _sprite;
  ControlledUpdateAnimation? _animation;
  Color? color;

  /// Tile size before [applyBleedingPixel] grows the component.
  ///
  /// The bleeding hack enlarges the *component* by up to two pixels so
  /// neighbouring tiles overlap. That is what avoids seams with antialiasing
  /// on, but for tiles cut from a tileset the overlap also stretches the
  /// sprite, and the stretched edge samples the neighbouring tile of the atlas.
  /// Keeping the nominal size lets us draw the sprite on its real cell when the
  /// layer is pixel perfect.
  late final Vector2 _nominalSize;

  /// How much is trimmed from each side of a tileset cell before drawing, in
  /// texels.
  ///
  /// Tiles in an atlas share their edges with the neighbouring tiles and
  /// usually have no padding. When the destination lands on a fractional
  /// pixel — which happens on every window size that makes the zoom
  /// fractional — the sample on the tile's edge can round into the next cell
  /// and paint a one pixel line of the neighbour's art. Half a texel is enough
  /// to keep every sample inside the cell and is not visible.
  static const double sourceInset = 0.5;

  TileComponent({
    required String spritePath,
    required Vector2 position,
    required Vector2 size,
    this.tileClass,
    this.color,
    Map<String, dynamic>? properties,
    double offsetX = 0,
    double offsetY = 0,
  }) {
    this.properties = properties;
    _nominalSize = size.clone();
    applyBleedingPixel(
      position: position,
      size: size,
      offsetX: offsetX,
      offsetY: offsetY,
      calculatePosition: true,
    );
    if (spritePath.isNotEmpty) {
      assetsLoader.add(
        AssetToLoad<Sprite>(
          Sprite.load(spritePath),
          (value) => _sprite = value,
        ),
      );
    }
  }

  TileComponent.fromSprite({
    required Sprite? sprite,
    required Vector2 position,
    required Vector2 size,
    this.tileClass,
    Map<String, dynamic>? properties,
    double offsetX = 0,
    double offsetY = 0,
    this.color,
  }) {
    this.properties = properties;
    id = '${position.x}/${position.y}';
    _nominalSize = size.clone();
    _sprite = sprite;
    applyBleedingPixel(
      position: position,
      size: size,
      offsetX: offsetX,
      offsetY: offsetY,
      calculatePosition: true,
    );
  }

  TileComponent.fromAnimation({
    required ControlledUpdateAnimation animation,
    required Vector2 position,
    required Vector2 size,
    this.tileClass,
    Map<String, dynamic>? properties,
    double offsetX = 0,
    double offsetY = 0,
  }) {
    this.properties = properties;
    id = '${position.x}/${position.y}';
    _nominalSize = size.clone();
    _animation = animation;
    applyBleedingPixel(
      position: position,
      size: size,
      offsetX: offsetX,
      offsetY: offsetY,
      calculatePosition: true,
    );
  }

  @override
  void render(Canvas canvas) {
    super.render(canvas);

    final rect = _drawRect;
    final translated = rect.left != 0 || rect.top != 0;
    if (translated) {
      canvas.save();
      canvas.translate(rect.left, rect.top);
    }
    final localRect = Rect.fromLTWH(0, 0, rect.width, rect.height);

    _animation?.render(
      canvas,
      size: Vector2(rect.width, rect.height),
      overridePaint: paint,
    );
    final sprite = _sprite;
    if (sprite != null) {
      canvas.drawImageRect(
        sprite.image,
        sourceRect(sprite),
        localRect,
        paint,
      );
    }
    if (color != null) {
      final previousColor = paint.color;
      canvas.drawRect(localRect, paint..color = color!);
      paint.color = previousColor;
    }
    if (translated) {
      canvas.restore();
    }
  }

  /// Rectangle the tile art occupies, in local coordinates.
  ///
  /// With [TileLayerComponent.pixelPerfect] on, antialiasing is off for the
  /// layer, so neighbouring tiles do not need to overlap to hide seams: every
  /// device pixel belongs to exactly one quad. Drawing on the nominal area
  /// keeps the atlas sampling inside the tile's own cell.
  Rect get _drawRect {
    final layer = parent;
    final pixelPerfect = layer is TileLayerComponent && layer.pixelPerfect;
    return nominalRect(size, _nominalSize, pixelPerfect: pixelPerfect);
  }

  /// Area of [renderedSize] that the tile art really covers.
  ///
  /// `applyBleedingPixel` grows the component by up to two pixels and moves it
  /// back by half of that, so the nominal area sits centred inside the
  /// rendered one.
  static Rect nominalRect(
    Vector2 renderedSize,
    Vector2 nominalSize, {
    required bool pixelPerfect,
  }) {
    if (!pixelPerfect) {
      return Rect.fromLTWH(0, 0, renderedSize.x, renderedSize.y);
    }
    return Rect.fromLTWH(
      (renderedSize.x - nominalSize.x) / 2,
      (renderedSize.y - nominalSize.y) / 2,
      nominalSize.x,
      nominalSize.y,
    );
  }

  /// Source rectangle used to draw [sprite].
  ///
  /// Tiles cut from a tileset share their edges with the neighbouring cells.
  /// When the destination lands on a fractional pixel the sample on the edge
  /// can round into the next cell and paint a line of the neighbour's art, so
  /// the source is trimmed by half a texel. Sprites that occupy the whole image
  /// are returned untouched.
  static Rect sourceRect(Sprite sprite, {double inset = sourceInset}) {
    return insetSourceRect(
      Rect.fromLTWH(
        sprite.srcPosition.x,
        sprite.srcPosition.y,
        sprite.srcSize.x,
        sprite.srcSize.y,
      ),
      Rect.fromLTWH(
        0,
        0,
        sprite.image.width.toDouble(),
        sprite.image.height.toDouble(),
      ),
      inset: inset,
    );
  }

  /// [sourceRect] without needing an image, so it can be unit tested.
  static Rect insetSourceRect(
    Rect source,
    Rect image, {
    double inset = sourceInset,
  }) {
    if (inset <= 0 || source == image) {
      return source;
    }
    // Never trim more than a quarter of the cell, so one pixel tiles survive.
    final dx = math.min(inset, source.width / 4);
    final dy = math.min(inset, source.height / 4);
    return Rect.fromLTRB(
      source.left + dx,
      source.top + dy,
      source.right - dx,
      source.bottom - dy,
    );
  }

  @override
  Paint get paint {
    if (parent is HasPaint) {
      return (parent! as HasPaint).paint;
    }
    return super.paint;
  }

  @override
  void update(double dt) {
    super.update(dt);
    _animation?.update(dt, size);
  }

  @override
  Future<void> onLoad() async {
    await super.onLoad();
    await _animation?.onLoad();
  }

  bool get containAnimation => _animation != null;

  @override
  int get priority => 0;

  @override
  void renderDebugMode(Canvas canvas) {}
}
