// ignore_for_file: constant_identifier_names

import 'dart:async';

import 'package:bonfire/base/base_game.dart';
import 'package:bonfire/bonfire.dart';
import 'package:bonfire/camera/bonfire_camera.dart';
import 'package:bonfire/color_filter/color_filter_component.dart';
import 'package:bonfire/joystick/joystick_map_explorer.dart';
import 'package:bonfire/lighting/lighting_component.dart';
import 'package:flame/camera.dart';
// ignore: implementation_imports
import 'package:flutter/widgets.dart' hide Viewport;

/// Is a customGame where all magic of the Bonfire happen.
abstract class BonfireGame extends BaseGame implements BonfireGameInterface {
  static const INTERVAL_UPDATE_ORDER = 500;

  /// Context used to access all Flutter power in your game.
  @override
  final BuildContext context;

  /// Represents the character controlled by the user in the game. Instances of
  ///  this class has actions and movements ready to be used and configured.
  @override
  final Player? player;

  /// The way you can draw things like life bars, stamina and settings.
  /// In another words, anything that you may add to the interface to the game.
  @override
  final GameInterface? interface;

  /// Represents a map (or world) where the game occurs.
  @override
  final GameMap map;

  /// The player-controlling component.
  @override
  final List<PlayerController>? playerControllers;

  /// Background of the game. This can be a color or custom component
  final GameBackground? background;

  /// Cache of visible components by type
  final Map<Type, List<GameComponent>> _visibleComponentsCache = {};

  /// Used to draw area collision in objects.
  @override
  final bool showCollisionArea;

  /// Color of the collision area when `showCollisionArea` is true
  @override
  final Color? collisionAreaColor;

  /// Used to configure lighting in the game
  final Color? lightingColorGame;

  @override
  final GlobalForcesSettings globalForces;

  @override
  SceneBuilderStatus sceneBuilderStatus = SceneBuilderStatus();

  // final List<GameComponent> _visibleComponents = List.empty(growable: true);
  // final List<ShapeHitbox> _visibleCollisions = List.empty(growable: true);
  late IntervalTick _intervalUpdateOder;

  ValueChanged<BonfireGame>? onReady;

  /// Components originally provided to the game (the [map], the [player]
  /// and any extra `components`). These are the components whose mounting
  /// (including any asynchronous work performed inside their own
  /// `onLoad`) must finish before the game is considered ready, see
  /// [_notifyGameMounted].
  late final List<Component> _initialWorldComponents;

  /// Lighting layer created by this game.
  ///
  /// The reference is captured in the constructor on purpose: while the
  /// component tree is being mounted Flame removes every child and re-adds
  /// them one by one, so `camera.viewport.children` is temporarily empty.
  /// Looking the layer up from another component's `onLoad` (for instance a
  /// `WorldMapByTiled` registering occluders) would fail with
  /// `Bad state: No element`.
  late final LightingInterface _lightingLayer;

  /// Color filter layer created by this game. Captured for the same reason as
  /// [_lightingLayer].
  late final ColorFilterInterface _colorFilterLayer;

  @override
  LightingInterface get lighting => _lightingLayer;

  @override
  ColorFilterInterface get colorFilter => _colorFilterLayer;

  @override
  Color backgroundColor() => _bgColor ?? super.backgroundColor();

  Color? _bgColor;

  bool _shouldUpdatePriority = false;

  @override
  BonfireCamera get camera => super.camera as BonfireCamera;

  @override
  set camera(CameraComponent newCameraComponent) {
    throw Exception('Is forbiden updade camera');
  }

  /// variable that keeps the highest rendering priority per frame.
  ///  This is used to determine the order in which to render the `interface`,
  ///  `lighting` and `joystick`
  int _highestPriority = 1000000;

  /// Get of the _highestPriority
  @override
  int get highestPriority => _highestPriority;

  BonfireGame({
    required this.context,
    required this.map,
    this.playerControllers,
    this.player,
    this.interface,
    List<GameComponent>? components,
    List<GameComponent>? hudComponents,
    this.background,
    bool debugMode = false,
    this.showCollisionArea = false,
    this.collisionAreaColor,
    this.lightingColorGame,
    this.onReady,
    Color? backgroundColor,
    GameColorFilter? colorFilter,
    CameraConfig? cameraConfig,
    GlobalForcesSettings? globalForces,
  })  : globalForces = globalForces ?? GlobalForcesSettings(),
        super(
          camera: BonfireCamera(
            config: cameraConfig,
            viewport: _getViewPort(cameraConfig),
            backdrop: background,
            hudComponents: [
              LightingComponent(
                color: lightingColorGame ?? const Color(0x00000000),
              ),
              ColorFilterComponent(
                colorFilter ?? GameColorFilter(),
              ),
              ...playerControllers ?? [],
              if (interface != null) interface,
              ...hudComponents ?? [],
            ],
          ),
          world: World(
            children: [
              map,
              if (player != null) player,
              ...components ?? [],
            ],
          ),
        ) {
    this.debugMode = debugMode;
    _bgColor = backgroundColor;
    final currentPlayer = player;
    _initialWorldComponents = [
      map,
      if (currentPlayer != null) currentPlayer,
      ...components ?? [],
    ];

    _lightingLayer =
        camera.viewport.children.whereType<LightingInterface>().first;
    _colorFilterLayer =
        camera.viewport.children.whereType<ColorFilterInterface>().first;

    _intervalUpdateOder = IntervalTick(
      INTERVAL_UPDATE_ORDER,
      onTick: _updateOrderPriorityMicrotask,
    );
  }

  @override
  FutureOr<void> onLoad() async {
    await super.onLoad();
    camera.viewport.children.query<PlayerController>().forEach((element) {
      if (!element.containObservers) {
        element.addObserver(
          player ?? JoystickMapExplorer(camera),
        );
      }
    });

    if (camera.config.target != null) {
      camera.follow(
        camera.config.target!,
        snap: true,
      );
    } else if (player != null && camera.config.startFollowPlayer) {
      camera.moveToPlayer();
    }

    unawaited(_waitForGameMounted());
  }

  bool _gameMounted = false;
  // Frame counter used to keep per-frame caches valid only for the current
  // frame. Incremented every update() call.
  int _frameCounter = 0;
  // Tracks the frame when a given Type cache was last updated.
  final Map<Type, int> _visibleComponentsCacheFrame = {};

  @override
  void update(double dt) {
    // A new frame starts here: bump the counter first so the updates and the
    // render of this frame share the same stamp, and per-frame caches
    // (visibility, `visibles<T>()`) are valid for exactly one frame.
    _frameCounter = _frameCounter + 1;
    super.update(dt);
    _intervalUpdateOder.update(dt);
  }

  @override
  int get frameCounter => _frameCounter;

  /// Waits until every component originally provided to the game (the
  /// [map], the [player] and any extra `components`) has fully finished
  /// loading *and* mounting before notifying that the game is ready.
  ///
  /// Relying only on `world.children.isNotEmpty` (as a previous
  /// implementation did) is not enough: Flame only adds a component to its
  /// parent's `children` set once that component's own `onLoad` has
  /// completed, but `isNotEmpty` becomes true as soon as *any single*
  /// component finishes mounting - not necessarily all of them. Components
  /// with heavier asynchronous `onLoad` (for instance a [Player] loading
  /// images/sprites) could therefore still be loading while [onReady] /
  /// [GameComponent.onGameMounted] already fired.
  Future<void> _waitForGameMounted() async {
    await Future.wait(_initialWorldComponents.map((c) => c.mounted));
    if (_gameMounted) {
      return;
    }
    _gameMounted = true;
    _notifyGameMounted();
  }

  @override
  Iterable<T> visibles<T extends GameComponent>() {
    final cached = _visibleComponentsCache[T];
    final cachedFrame = _visibleComponentsCacheFrame[T];
    if (cached != null && cachedFrame == _frameCounter) {
      return cached.cast<T>();
    }

    // Rebuild cache for this type for the current frame.
    final rebuilt = world.children
        .whereType<T>()
        .where((e) => e.isVisible)
        .toList(growable: false);
    _visibleComponentsCache[T] = rebuilt.cast<GameComponent>();
    _visibleComponentsCacheFrame[T] = _frameCounter;
    return rebuilt;
  }

  @override
  Iterable<Enemy> livingEnemies({bool onlyVisible = false}) {
    return enemies(onlyVisible: onlyVisible)
        .where((element) => !element.isDead);
  }

  @override
  Iterable<Enemy> enemies({bool onlyVisible = false}) {
    return query<Enemy>(onlyVisible: onlyVisible);
  }

  @override
  Iterable<GameDecoration> decorations({bool onlyVisible = false}) {
    return query<GameDecoration>(onlyVisible: onlyVisible);
  }

  @override
  Iterable<WithLife> attackables({bool onlyVisible = false}) {
    return query<WithLife>(onlyVisible: onlyVisible);
  }

  @override
  Iterable<T> query<T extends GameComponent>({bool onlyVisible = false}) {
    if (onlyVisible) {
      return visibles<T>();
    }
    return world.children.query<T>();
  }

  @override
  Vector2 worldToScreen(Vector2 position) {
    final worldPosition = camera.worldToScreen(position);
    return viewportPositionToGlobal(
      worldPosition,
    );
  }

  @override
  Vector2 screenToWorld(Vector2 position) {
    final viewportPosition = globalToViewportPosition(
      position,
    );
    return camera.screenToWorld(viewportPosition);
  }

  @override
  Vector2 globalToViewportPosition(Vector2 position) {
    return camera.viewport.globalToLocal(position);
  }

  @override
  Vector2 viewportPositionToGlobal(Vector2 position) {
    return camera.viewport.localToGlobal(position);
  }

  @override
  bool isVisibleInCamera(PositionComponent c) {
    if (!hasLayout) {
      return false;
    }
    if (c.isRemoving) {
      return false;
    }
    if (!(camera.world?.isMounted ?? false) || !c.isMounted) {
      return false;
    }
    // A [GameComponent] may draw outside its own rect (tall sprites, auras,
    // shadows), so it answers with its own [GameComponent.cullingRect].
    final rect = c is GameComponent ? c.cullingRect : c.toAbsoluteRect();
    return camera.visibleWorldRect.overlaps(rect);
  }

  /// Use this method to change default observer of the Joystick events.
  @override
  void addJoystickObserver(
    PlayerControllerListener target, {
    bool cleanObservers = false,
    bool moveCameraToTarget = false,
  }) {
    if (cleanObservers) {
      playerControllers?.forEach(
        (c) => c.cleanObservers(),
      );
    }
    playerControllers?.forEach(
      (c) => c.addObserver(target),
    );
    if (moveCameraToTarget && target is GameComponent) {
      camera.follow(target as GameComponent);
    }
  }

  @override
  void startScene(List<SceneAction> actions, {void Function()? onComplete}) {
    if (!sceneBuilderStatus.isRunning) {
      add(SceneBuilderComponent(actions, onComplete: onComplete));
    }
  }

  @override
  void stopScene() {
    world.children
        .whereType<SceneBuilderComponent>()
        .firstOrNull
        ?.removeFromParent();
  }

  @override
  void onDetach() {
    _notifyGameDetach();
    super.onDetach();
  }

  @override
  void enableGestures(bool enable) {
    enabledGestures = enable;
  }

  @override
  void enableKeyboard(bool enable) {
    enabledKeyboard = enable;
  }

  void requestUpdatePriority() {
    _shouldUpdatePriority = true;
  }

  @override
  FutureOr<void> add(Component component) {
    if (component is CameraComponent || component is World) {
      super.add(component);
    } else {
      return world.add(component);
    }
  }

  @override
  Future<void> addAll(Iterable<Component> components) {
    return world.addAll(components);
  }

  /// reorder components by priority
  void _updateOrderPriority() {
    world.rebalanceChildren();
    _highestPriority = world.children.last.priority;
  }

  /// Used to generate numbers to create your animations or anythings
  @override
  ValueGeneratorComponent generateValues(
    Duration duration, {
    double begin = 0.0,
    double end = 1.0,
    Curve curve = Curves.linear,
    Curve? reverseCurve,
    bool autoStart = true,
    bool infinite = false,
    VoidCallback? onFinish,
    ValueChanged<double>? onChange,
  }) {
    final valueGenerator = ValueGeneratorComponent(
      duration,
      end: end,
      begin: begin,
      curve: curve,
      reverseCurve: reverseCurve,
      onFinish: onFinish,
      onChange: onChange,
      autoStart: autoStart,
      infinite: infinite,
    );
    add(valueGenerator);
    return valueGenerator;
  }

  void _updateOrderPriorityMicrotask() {
    if (_shouldUpdatePriority) {
      _shouldUpdatePriority = false;
      _updateOrderPriority();
    }
  }

  void _notifyGameMounted() {
    void gameMontedComp(GameComponent c) => c.onGameMounted();
    query<GameComponent>().forEach(gameMontedComp);
    camera.world?.children.query<GameComponent>().forEach(gameMontedComp);
    onReady?.call(this);
  }

  void _notifyGameDetach() {
    FollowerWidget.removeAll();
    void gameDetachComp(GameComponent c) => c.onGameDetach();
    query<GameComponent>().forEach(gameDetachComp);
    for (final child in camera.children) {
      if (child is GameComponent) {
        child.onGameDetach();
      }
      child.children.query<GameComponent>().forEach(gameDetachComp);
    }
  }

  @override
  Vector2 get worldsize => map.size;

  @override
  Iterable<T> queryHud<T extends Component>() {
    return camera.viewport.children.query<T>();
  }

  @override
  FutureOr<void> addHud(Component component) {
    return camera.viewport.add(component);
  }

  static Viewport? _getViewPort(CameraConfig? cameraConfig) {
    if (cameraConfig?.resolution != null) {
      return FixedResolutionViewport(
        resolution: cameraConfig!.resolution!,
      );
    }
    return null;
  }
}
