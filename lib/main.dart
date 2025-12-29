import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flame/components.dart';
import 'package:flame/events.dart';
import 'package:flame/game.dart';
import 'package:flame/text.dart';
import 'package:flutter/services.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);
  runApp(
    const MaterialApp(
      title: 'FingerLock',
      debugShowCheckedModeBanner: false,
      home: GameWidget<FingerLockGame>.controlled(
        gameFactory: FingerLockGame.new,
      ),
    ),
  );
}

enum NodeState { idle, active, fail }

class SecurityNode extends CircleComponent
    with HasGameReference<FingerLockGame>, TapCallbacks, DragCallbacks {
  static const double nodeRadius = 60.0;
  static const double toleranceRadius = 2.0; // Pequeño margen para compensar errores de precisión en cálculos

  NodeState _state = NodeState.idle;
  bool _isTouching = false;
  
  // Guardar la posición global del toque (en el espacio del juego)
  Vector2? _globalTouchPosition;
  // Guardar el offset inicial del toque relativo al centro del círculo
  Vector2? _touchOffsetFromCenter;

  final Color _nodeColor;
  
  SecurityNode({required Vector2 position, required Color color})
      : _nodeColor = color,
        super(
          radius: nodeRadius,
          position: position,
          anchor: Anchor.center,
          paint: Paint()
            ..style = PaintingStyle.fill
            ..color = color,
        );

  @override
  Future<void> onLoad() async {
    super.onLoad();
  }

  NodeState get state => _state;

  @override
  void update(double dt) {
    super.update(dt);

    if (_state == NodeState.active) {
      // Verificar continuamente si el dedo sigue dentro del círculo
      if (_isTouching && _globalTouchPosition != null) {
        // Con anchor: Anchor.center, position ya es el centro del círculo
        // Calcular la distancia desde el centro del círculo al toque
        final distanceToTouch = (_globalTouchPosition! - position).length;
        // Usar radio con tolerancia para dar más margen de error
        final effectiveRadius = nodeRadius + toleranceRadius;
        
        // Verificar si el dedo está dentro del círculo
        if (distanceToTouch > effectiveRadius) {
          // El dedo salió del círculo - GAME OVER
          _setState(NodeState.fail, triggerGameOver: true);
          _isTouching = false;
          _globalTouchPosition = null;
          _touchOffsetFromCenter = null;
        }
      }
    }
  }

  void _setState(NodeState newState, {bool triggerGameOver = false}) {
    if (_state == newState) return;

    _state = newState;
    _updateColor();

    if (newState == NodeState.fail) {
      // Solo notificar game over si se solicita explícitamente
      if (triggerGameOver) {
        game.onGameOver();
      }
    }
  }

  void _updateColor() {
    switch (_state) {
      case NodeState.idle:
        paint.color = _nodeColor.withOpacity(0.5);
        break;
      case NodeState.active:
        paint.color = _nodeColor;
        break;
      case NodeState.fail:
        paint.color = Colors.red;
        break;
    }
  }

  @override
  void renderTree(Canvas canvas) {
    // Renderizar el círculo
    super.renderTree(canvas);
  }

  @override
  bool onTapDown(TapDownEvent event) {
    print('DEBUG: SecurityNode onTapDown llamado');
    // Intentar obtener canvasPosition, si no está disponible usar localPosition
    Vector2 globalPos;
    try {
      globalPos = event.canvasPosition;
    } catch (e) {
      // Si canvasPosition no está disponible, calcular desde localPosition
      // Para CircleComponent con anchor.center, localPosition es relativo a la esquina del bounding box
      final localPos = event.localPosition;
      final centerRelativePos = localPos - Vector2(radius, radius);
      globalPos = position + centerRelativePos;
      print('DEBUG: Usando localPosition calculado: $globalPos');
    }
    
    if (_state == NodeState.idle) {
      // Calcular la distancia desde el centro del círculo al toque
      // position es el centro del círculo (anchor: Anchor.center)
      final distanceToCenter = (globalPos - position).length;
      
      print('DEBUG onTapDown: globalPos: $globalPos, posición círculo: $position, distancia: $distanceToCenter, radio: $nodeRadius');
      
      // Verificar si el toque está dentro del círculo
      if (distanceToCenter <= nodeRadius) {
        _isTouching = true;
        // Guardar la posición global del toque
        _globalTouchPosition = globalPos;
        // Guardar el offset relativo al centro
        _touchOffsetFromCenter = globalPos - position;
        _setState(NodeState.active);
        return true;
      } else {
        // El toque está fuera del círculo, no activar
        print('DEBUG: Toque fuera del círculo. distancia: $distanceToCenter > radio: $nodeRadius');
        return false;
      }
    }
    return false;
  }

  @override
  bool onDragStart(DragStartEvent event) {
    super.onDragStart(event);
    if (_state == NodeState.active) {
      _isTouching = true;
      // Intentar obtener canvasPosition, si no calcular desde localPosition
      Vector2 globalPos;
      try {
        globalPos = event.canvasPosition;
      } catch (e) {
        final localPos = event.localPosition;
        final centerRelativePos = localPos - Vector2(radius, radius);
        globalPos = position + centerRelativePos;
      }
      _globalTouchPosition = globalPos;
      // Guardar el offset relativo al centro
      _touchOffsetFromCenter = globalPos - position;
      return true;
    }
    return false;
  }

  @override
  bool onDragUpdate(DragUpdateEvent event) {
    super.onDragUpdate(event);
    if (_state == NodeState.active && _isTouching) {
      // CRÍTICO: Intentar obtener posición global del evento
      // Cada círculo debe rastrear solo su propio toque
      Vector2? globalPos;
      try {
        globalPos = event.canvasEndPosition;
      } catch (e) {
        // Si canvasEndPosition no está disponible, usar offset relativo
        // que se guardó cuando se inició el toque
        if (_touchOffsetFromCenter != null) {
          globalPos = position + _touchOffsetFromCenter!;
        }
      }
      
      if (globalPos != null) {
        _globalTouchPosition = globalPos;
        _touchOffsetFromCenter = globalPos - position;
        
        // NO verificar la distancia aquí en onDragUpdate
        // La verificación se hace en update() solo cuando el círculo se está moviendo
        // Esto evita falsos positivos cuando el dedo se mueve ligeramente al presionar
      }
      return true;
    }
    return false;
  }

  @override
  bool onDragEnd(DragEndEvent event) {
    super.onDragEnd(event);
    if (_state == NodeState.active) {
      _isTouching = false;
      _globalTouchPosition = null;
      // Se soltó el dedo mientras estaba activo - GAME OVER
      _setState(NodeState.fail, triggerGameOver: true);
      return true;
    }
    return false;
  }

  @override
  bool onTapUp(TapUpEvent event) {
    if (_state == NodeState.active) {
      _isTouching = false;
      _globalTouchPosition = null;
      // Se soltó el dedo mientras estaba activo - GAME OVER
      _setState(NodeState.fail, triggerGameOver: true);
      return true;
    }
    return false;
  }

  void reset() {
    _setState(NodeState.idle);
    _globalTouchPosition = null;
    _touchOffsetFromCenter = null;
    _isTouching = false;
  }
}

class GlobalTouchTracker extends RectangleComponent
    with HasGameReference<FingerLockGame>, TapCallbacks, DragCallbacks {
  
  GlobalTouchTracker() : super(
    size: Vector2.zero(), // Se actualizará en onLoad
    paint: Paint()..style = PaintingStyle.fill..color = Colors.transparent,
  );
  
  @override
  Future<void> onLoad() async {
    super.onLoad();
    // Hacer que el componente cubra toda la pantalla
    size = game.size;
    position = Vector2.zero();
    anchor = Anchor.topLeft;
  }
  
  @override
  void onGameResize(Vector2 size) {
    super.onGameResize(size);
    // Actualizar el tamaño cuando cambia el tamaño del juego
    this.size = size;
  }
  
  @override
  bool onTapDown(TapDownEvent event) {
    print('DEBUG: GlobalTouchTracker onTapDown llamado');
    // Para RectangleComponent con anchor.topLeft en (0,0), localPosition es directamente global
    // Intentar canvasPosition primero, si no usar localPosition
    Vector2 globalPos;
    try {
      globalPos = event.canvasPosition;
    } catch (e) {
      // Si no está disponible, usar localPosition que debería ser global ya que estamos en (0,0)
      globalPos = event.localPosition;
    }
    print('DEBUG: GlobalTouchTracker posición: $globalPos');
    game.updateTouchPosition(globalPos);
    return false; // Permitir que otros componentes manejen el evento
  }
  
  @override
  bool onTapUp(TapUpEvent event) {
    // Limpiar la posición del toque cuando se suelta
    game.updateTouchPosition(null);
    return false;
  }
  
  @override
  bool onDragStart(DragStartEvent event) {
    print('DEBUG: GlobalTouchTracker onDragStart llamado');
    // Intentar canvasPosition primero, si no usar localPosition
    Vector2 globalPos;
    try {
      globalPos = event.canvasPosition;
    } catch (e) {
      globalPos = event.localPosition;
    }
    game.updateTouchPosition(globalPos);
    return false;
  }
  
  @override
  bool onDragUpdate(DragUpdateEvent event) {
    // Intentar obtener la posición desde canvasEndPosition
    Vector2? globalPos;
    try {
      globalPos = event.canvasEndPosition;
      if (globalPos != null) {
        game.updateTouchPosition(globalPos);
      }
    } catch (e) {
      // Si canvasEndPosition no está disponible, mantener la última posición conocida
      // La posición se actualizará desde SecurityNode.onDragUpdate que tiene acceso al evento
      print('DEBUG: GlobalTouchTracker no pudo obtener canvasEndPosition: $e');
    }
    return false;
  }
  
  @override
  bool onDragEnd(DragEndEvent event) {
    // Limpiar la posición del toque cuando termina el arrastre
    game.updateTouchPosition(null);
    return false;
  }
}

class TouchDebugLine extends Component with HasGameReference<FingerLockGame> {
  final List<Vector2> _touchPoints = [];
  final List<Vector2> _circleCenters = [];
  final List<double> _circleRadii = [];
  static const int maxPoints = 100;
  bool _isDebugMode = false;

  void setDebugMode(bool enabled) {
    _isDebugMode = enabled;
  }

  void addTouchPoint(Vector2 position) {
    if (!_isDebugMode) return;
    _touchPoints.add(position);
    if (_touchPoints.length > maxPoints) {
      _touchPoints.removeAt(0);
    }
  }

  void addDebugCircle(Vector2 center, double radius) {
    if (!_isDebugMode) return;
    _circleCenters.add(center);
    _circleRadii.add(radius);
    if (_circleCenters.length > 10) {
      _circleCenters.removeAt(0);
      _circleRadii.removeAt(0);
    }
  }

  void clear() {
    _touchPoints.clear();
    _circleCenters.clear();
    _circleRadii.clear();
  }

  @override
  void render(Canvas canvas) {
    if (!_isDebugMode) return;

    // Dibujar círculos de detección (área efectiva) - AZUL
    final circlePaint = Paint()
      ..color = Colors.blue.withOpacity(0.3)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;
    
    for (int i = 0; i < _circleCenters.length; i++) {
      canvas.drawCircle(
        Offset(_circleCenters[i].x, _circleCenters[i].y),
        _circleRadii[i],
        circlePaint,
      );
    }

    if (_touchPoints.length < 2) return;

    // Dibujar línea del toque - AMARILLO
    final paint = Paint()
      ..color = Colors.yellow.withOpacity(0.5)
      ..strokeWidth = 3.0
      ..style = PaintingStyle.stroke;

    final path = Path();
    path.moveTo(_touchPoints[0].x, _touchPoints[0].y);
    for (int i = 1; i < _touchPoints.length; i++) {
      path.lineTo(_touchPoints[i].x, _touchPoints[i].y);
    }
    canvas.drawPath(path, paint);

    // Dibujar puntos individuales - AMARILLO
    final pointPaint = Paint()
      ..color = Colors.yellow
      ..style = PaintingStyle.fill;
    
    for (final point in _touchPoints) {
      canvas.drawCircle(Offset(point.x, point.y), 3.0, pointPaint);
    }
  }
}

class GameOverText extends TextComponent with HasGameReference<FingerLockGame> {
  bool _isVisible = false;

  GameOverText()
      : super(
          text: 'GAME OVER',
          textRenderer: TextPaint(
            style: const TextStyle(
              fontSize: 48,
              fontWeight: FontWeight.bold,
              color: Colors.redAccent,
              letterSpacing: 2.0,
            ),
          ),
        );

  @override
  Future<void> onLoad() async {
    super.onLoad();
    anchor = Anchor.center;
    position = game.size / 2;
  }

  @override
  void render(Canvas canvas) {
    if (_isVisible) {
      super.render(canvas);
    }
  }

  void show() {
    _isVisible = true;
  }

  void hide() {
    _isVisible = false;
  }
}

class RestartButton extends RectangleComponent
    with HasGameReference<FingerLockGame>, TapCallbacks {
  RestartButton()
      : super(
          size: Vector2(120, 40),
          paint: Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.0
            ..color = Colors.black,
        );

  late TextComponent _text;

  @override
  Future<void> onLoad() async {
    super.onLoad();
    anchor = Anchor.bottomLeft;
    position = Vector2(20, game.size.y - 20);

    _text = TextComponent(
      text: 'RESTART',
      textRenderer: TextPaint(
        style: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.bold,
          color: Colors.black,
        ),
      ),
      anchor: Anchor.center,
      position: size / 2,
    );
    add(_text);
  }

  @override
  bool onTapDown(TapDownEvent event) {
    game.resetGame();
    return true;
  }
}

class TimerComponent extends TextComponent with HasGameReference<FingerLockGame> {
  double _timeRemaining = 5.0; // Tiempo inicial en segundos
  bool _isRunning = false;
  
  TimerComponent()
      : super(
          text: '5.0',
          textRenderer: TextPaint(
            style: const TextStyle(
              fontSize: 32,
              fontWeight: FontWeight.bold,
              color: Colors.black,
            ),
          ),
        );

  @override
  Future<void> onLoad() async {
    super.onLoad();
    anchor = Anchor.bottomRight;
    position = Vector2(game.size.x - 20, game.size.y - 20);
  }

  @override
  void update(double dt) {
    super.update(dt);
    if (_isRunning && _timeRemaining > 0) {
      _timeRemaining -= dt;
      if (_timeRemaining <= 0) {
        _timeRemaining = 0;
        text = _timeRemaining.toStringAsFixed(1);
        game.onTimerComplete();
      } else {
        text = _timeRemaining.toStringAsFixed(1);
      }
    }
  }

  void start(double duration) {
    _timeRemaining = duration;
    _isRunning = true;
    text = _timeRemaining.toStringAsFixed(1);
  }

  void stop() {
    _isRunning = false;
  }

  void reset(double duration) {
    _timeRemaining = duration;
    _isRunning = false;
    text = _timeRemaining.toStringAsFixed(1);
  }

  @override
  void onGameResize(Vector2 size) {
    super.onGameResize(size);
    position = Vector2(size.x - 20, size.y - 20);
  }
}

class FingerLockGame extends FlameGame with HasGameReference {
  final List<SecurityNode> _securityNodes = [];
  GameOverText? _gameOverText;
  RestartButton? _restartButton;
  TouchDebugLine? _touchDebugLine;
  TimerComponent? _timerComponent;
  Vector2? _currentTouchPosition;
  
  static const int initialCircles = 2; // Empezar con 2 círculos
  static const int maxCircles = 5; // Máximo de 5 círculos
  static const double timerDuration = 5.0; // Duración del temporizador en segundos
  
  // Colores del Twister (se reutilizan si hay más círculos que colores)
  static const List<Color> _twisterColors = [
    Colors.red,
    Colors.yellow,
    Colors.blue,
    Colors.green,
    Colors.purple,
  ];

  final Random _random = Random();

  @override
  Color backgroundColor() => Colors.white;
  
  Vector2? get currentTouchPosition => _currentTouchPosition;
  
  void updateTouchPosition(Vector2? position) {
    _currentTouchPosition = position;
  }
  
  // Obtener todos los nodos de seguridad (para verificación de colisiones)
  List<SecurityNode> getAllSecurityNodes() {
    return _securityNodes;
  }
  
  // Generar una posición aleatoria que no colisione con otros círculos existentes
  Vector2 _generateRandomPosition(Vector2 gameSize, List<Vector2> existingPositions) {
    Vector2 newPosition;
    int attempts = 0;
    const maxAttempts = 100;
    const minDistance = SecurityNode.nodeRadius * 2 + 20; // Distancia mínima entre centros
    
    do {
      newPosition = Vector2(
        SecurityNode.nodeRadius + _random.nextDouble() * (gameSize.x - SecurityNode.nodeRadius * 2),
        SecurityNode.nodeRadius + _random.nextDouble() * (gameSize.y - SecurityNode.nodeRadius * 2),
      );
      attempts++;
      
      // Verificar que no colisione con ningún círculo existente
      bool hasCollision = false;
      for (final existingPos in existingPositions) {
        final distance = (newPosition - existingPos).length;
        if (distance < minDistance) {
          hasCollision = true;
          break;
        }
      }
      
      if (!hasCollision) {
        return newPosition;
      }
    } while (attempts < maxAttempts);
    
    // Si no se puede encontrar una posición válida después de muchos intentos,
    // devolver una posición por defecto
    return Vector2(gameSize.x / 2, gameSize.y / 2);
  }
  
  // Obtener color para un círculo (reutiliza colores si hay más círculos que colores)
  Color _getColorForCircle(int index) {
    return _twisterColors[index % _twisterColors.length];
  }
  
  // Spawnear un nuevo círculo en una posición aleatoria
  void _spawnNewCircle() {
    if (_securityNodes.length >= maxCircles) return;
    
    // Verificar que todos los círculos existentes estén activos (presionados)
    // Si alguno no está activo, game over
    for (final node in _securityNodes) {
      if (node.state != NodeState.active) {
        onGameOver();
        return;
      }
    }
    
    final gameSize = size;
    final existingPositions = _securityNodes.map((node) => node.position).toList();
    final newPosition = _generateRandomPosition(gameSize, existingPositions);
    
    final node = SecurityNode(
      position: newPosition,
      color: _getColorForCircle(_securityNodes.length),
    );
    _securityNodes.add(node);
    add(node);
    
    // Si no hemos alcanzado el máximo, reiniciar el temporizador
    if (_securityNodes.length < maxCircles) {
      _timerComponent?.start(timerDuration);
    } else {
      _timerComponent?.stop();
    }
  }
  
  // Método llamado cuando el temporizador llega a 0
  void onTimerComplete() {
    _spawnNewCircle();
  }

  @override
  Future<void> onLoad() async {
    await super.onLoad();
    
    // Agregar componente para rastrear todos los toques globalmente PRIMERO
    add(GlobalTouchTracker());
    
    // Crear los círculos iniciales (2) en posiciones aleatorias
    final gameSize = size;
    final existingPositions = <Vector2>[];
    
    for (int i = 0; i < initialCircles; i++) {
      final position = _generateRandomPosition(gameSize, existingPositions);
      existingPositions.add(position);
      
      final node = SecurityNode(
        position: position,
        color: _getColorForCircle(i),
      );
      _securityNodes.add(node);
      add(node);
    }
    
    // Crear el texto de Game Over
    _gameOverText = GameOverText();
    add(_gameOverText!);
    
    // Crear el botón de reinicio
    _restartButton = RestartButton();
    add(_restartButton!);
    
    // Crear el temporizador
    _timerComponent = TimerComponent();
    add(_timerComponent!);
    _timerComponent!.start(timerDuration);
    
    // Crear la línea de debug para seguir el toque (solo en modo debug)
    _touchDebugLine = TouchDebugLine();
    _touchDebugLine!.setDebugMode(false);
    add(_touchDebugLine!);
  }
  
  void addTouchDebugPoint(Vector2 position) {
    _touchDebugLine?.addTouchPoint(position);
  }
  
  void addDebugCircle(Vector2 center, double radius) {
    _touchDebugLine?.addDebugCircle(center, radius);
  }

  @override
  void onGameResize(Vector2 size) {
    super.onGameResize(size);
    // Re-centrar el texto de Game Over
    if (_gameOverText != null) {
      _gameOverText!.position = size / 2;
    }
    // Re-posicionar el botón de reinicio
    if (_restartButton != null) {
      _restartButton!.position = Vector2(20, size.y - 20);
    }
    // El temporizador se reposiciona automáticamente en onGameResize
  }

  void onGameOver() {
    _gameOverText?.show();
    _timerComponent?.stop();
  }

  void resetGame() {
    // Remover todos los nodos actuales
    for (final node in _securityNodes) {
      remove(node);
    }
    _securityNodes.clear();
    
    // Crear de nuevo los círculos iniciales
    final gameSize = size;
    final existingPositions = <Vector2>[];
    
    for (int i = 0; i < initialCircles; i++) {
      final position = _generateRandomPosition(gameSize, existingPositions);
      existingPositions.add(position);
      
      final node = SecurityNode(
        position: position,
        color: _getColorForCircle(i),
      );
      _securityNodes.add(node);
      add(node);
    }
    
    _gameOverText?.hide();
    _touchDebugLine?.clear();
    _timerComponent?.reset(timerDuration);
    _timerComponent?.start(timerDuration);
  }
}


