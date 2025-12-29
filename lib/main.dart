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

class DirectionArrow {
  static const double arrowSize = 12.0;
  Vector2? _direction;
  
  void updateDirection(Vector2? direction) {
    _direction = direction;
  }
}

class SecurityNode extends CircleComponent
    with HasGameReference<FingerLockGame>, TapCallbacks, DragCallbacks {
  static const double nodeRadius = 60.0;
  static const double moveSpeed = 50.0; // píxeles por segundo
  static const double toleranceRadius = 2.0; // Pequeño margen para compensar errores de precisión en cálculos

  NodeState _state = NodeState.idle;
  Vector2? _targetPosition;
  Vector2? _nextTargetPosition; // Siguiente objetivo (para mostrar flecha roja)
  bool _isTouching = false;
  final Random _random = Random();
  DirectionArrow? _directionArrow;
  DirectionArrow? _nextDirectionArrow; // Flecha roja para la siguiente dirección
  
  // Guardar la posición global del toque (en el espacio del juego)
  // Esto permite calcular la posición local correctamente aunque el círculo se mueva
  Vector2? _globalTouchPosition;
  // Guardar el offset inicial del toque relativo al centro del círculo
  // Esto nos permite calcular la posición del toque en cada frame
  Vector2? _touchOffsetFromCenter;
  // Flag para saber si el círculo ya comenzó a moverse
  bool _hasStartedMoving = false;
  // Guardar la posición inicial cuando se activa
  Vector2? _initialPosition;
  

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
    // Crear las flechas de dirección (solo almacenan la dirección, no son componentes)
    _directionArrow = DirectionArrow();
    _nextDirectionArrow = DirectionArrow();
  }

  NodeState get state => _state;

  @override
  void update(double dt) {
    super.update(dt);

    if (_state == NodeState.active) {
      // Solo mover si el juego permite el movimiento (todos los nodos están presionados)
      if (!game.canNodesMove()) {
        // Si no todos están presionados, no generar objetivos ni moverse
        _targetPosition = null;
        _nextTargetPosition = null;
        _directionArrow?.updateDirection(null);
        _nextDirectionArrow?.updateDirection(null);
        return;
      }
      
      // Mover hacia el objetivo si existe
      if (_targetPosition != null) {
        final direction = _targetPosition! - position;
        final distance = direction.length;

        // Actualizar la dirección de la flecha blanca (dirección actual)
        if (_directionArrow != null && distance > 0.1) {
          _directionArrow!.updateDirection(direction);
        }

        // Calcular tiempo restante para llegar al objetivo
        final timeRemaining = distance / moveSpeed;
        
        // Si faltan 2 segundos o menos, generar y mostrar el siguiente objetivo
        if (timeRemaining <= 2.0 && _nextTargetPosition == null) {
          _generateNextTarget();
        }
        
        // Actualizar la dirección de la flecha roja (siguiente dirección)
        if (_nextTargetPosition != null && _nextDirectionArrow != null) {
          final nextDirection = _nextTargetPosition! - position;
          if (nextDirection.length > 0.1) {
            _nextDirectionArrow!.updateDirection(nextDirection);
          }
        }

        if (distance > 5.0) {
          // Mover suavemente hacia el objetivo
          final moveDistance = moveSpeed * dt;
          if (distance <= moveDistance) {
            // Verificar colisión antes de llegar al objetivo
            if (!_wouldCollideWithOtherNodes(_targetPosition!)) {
              position.setFrom(_targetPosition!);
              
              // Verificar si hay colisión actual después de moverse
              final collidingNode = _getCollidingNode();
              if (collidingNode != null) {
                // Si hay colisión, cambiar dirección de ambos círculos
                _handleCollision(collidingNode);
              }
            } else {
              // Si hay colisión inminente, cambiar dirección inmediatamente
              final collidingNode = _getCollidingNode();
              if (collidingNode != null) {
                _handleCollision(collidingNode);
              } else {
                // Si no hay colisión actual pero el objetivo causaría colisión,
                // generar un nuevo objetivo
                _generateRandomTarget();
              }
            }
            // Cambiar al siguiente objetivo y limpiar
            _targetPosition = _nextTargetPosition;
            _nextTargetPosition = null;
            _nextDirectionArrow?.updateDirection(null);
            
            // Si no hay siguiente objetivo, generar uno nuevo
            if (_targetPosition == null) {
              _generateRandomTarget();
            }
          } else {
            // Calcular la nueva posición
            final newPosition = position + direction.normalized() * moveDistance;
            // Verificar colisión antes de moverse
            if (!_wouldCollideWithOtherNodes(newPosition)) {
              position.setFrom(newPosition);
              
              // Verificar si hay colisión actual después de moverse
              final collidingNode = _getCollidingNode();
              if (collidingNode != null) {
                // Si hay colisión, cambiar dirección de ambos círculos
                _handleCollision(collidingNode);
              }
            } else {
              // Si hay colisión inminente, cambiar dirección inmediatamente
              final collidingNode = _getCollidingNode();
              if (collidingNode != null) {
                _handleCollision(collidingNode);
              } else {
                // Si no hay colisión actual pero la nueva posición causaría colisión,
                // intentar evitar moviéndose en otra dirección
                _tryAvoidCollision(newPosition, dt);
              }
            }
          }
        } else {
          // Llegamos al objetivo, cambiar al siguiente
          _targetPosition = _nextTargetPosition;
          _nextTargetPosition = null;
          _nextDirectionArrow?.updateDirection(null);
          
          // Si no hay siguiente objetivo, generar uno nuevo
          if (_targetPosition == null) {
            _generateRandomTarget();
          }
        }
      } else {
        // Generar primer objetivo
        _generateRandomTarget();
      }
      
      // Si no hay dirección válida, ocultar la flecha
      if (_targetPosition == null && _directionArrow != null) {
        _directionArrow!.updateDirection(null);
      }

      // NO actualizar _globalTouchPosition aquí basándonos en el offset
      // Solo debe actualizarse cuando realmente obtenemos la posición del toque en los eventos
      // El offset solo se usa como referencia, no para calcular la posición en cada frame
      
      // Marcar que el círculo comenzó a moverse si se ha desplazado desde su posición inicial
      // Esperamos a que se mueva al menos 30 píxeles desde donde estaba cuando se activó
      if (_initialPosition != null) {
        final distanceFromStart = (position - _initialPosition!).length;
        if (distanceFromStart > 30.0) {
          _hasStartedMoving = true;
        }
      }
      
      // Verificar continuamente si el dedo sigue dentro del círculo
      // Solo verificamos si el círculo ya comenzó a moverse
      // Usamos _globalTouchPosition que solo se actualiza cuando este círculo específico recibe eventos
      if (_isTouching && _globalTouchPosition != null && _hasStartedMoving) {
        // Con anchor: Anchor.center, position ya es el centro del círculo
        // Calcular la distancia desde el centro del círculo al toque
        final distanceToTouch = (_globalTouchPosition! - position).length;
        // Usar radio con tolerancia para dar más margen de error
        final effectiveRadius = nodeRadius + toleranceRadius;
        
        // Debug: agregar punto a la línea de debug
        game.addTouchDebugPoint(_globalTouchPosition!);
        
        // Debug: también dibujar el círculo de detección
        // position ya es el centro porque anchor es Anchor.center
        game.addDebugCircle(position, effectiveRadius);
        
        // Debug: imprimir información
        if (distanceToTouch > effectiveRadius * 0.9) {
          print('DEBUG: Distancia: $distanceToTouch, Radio efectivo: $effectiveRadius, Diferencia: ${distanceToTouch - effectiveRadius}');
        }
        
        // Verificar si el dedo está dentro del círculo
        if (distanceToTouch > effectiveRadius) {
          // El dedo salió del círculo - GAME OVER
          print('DEBUG: GAME OVER - Distancia: $distanceToTouch, Radio: $effectiveRadius');
          _setState(NodeState.fail, triggerGameOver: true);
          _isTouching = false;
          _globalTouchPosition = null;
          _touchOffsetFromCenter = null;
          _hasStartedMoving = false;
          _initialPosition = null;
        }
      }
    }
  }

  // Verificar si una posición causaría colisión con otros nodos
  bool _wouldCollideWithOtherNodes(Vector2 testPosition) {
    final otherNodes = game.getAllSecurityNodes();
    for (final otherNode in otherNodes) {
      // No verificar colisión consigo mismo
      if (otherNode == this) continue;
      
      // Calcular distancia entre centros
      final distance = (testPosition - otherNode.position).length;
      // Si la distancia es menor que la suma de los radios, hay colisión
      // Como nodeRadius es estático, todos los nodos tienen el mismo radio
      final minDistance = nodeRadius * 2;
      if (distance < minDistance) {
        return true;
      }
    }
    return false;
  }
  
  // Detectar colisión actual con otros nodos y devolver el nodo con el que colisiona
  SecurityNode? _getCollidingNode() {
    final otherNodes = game.getAllSecurityNodes();
    for (final otherNode in otherNodes) {
      // No verificar colisión consigo mismo
      if (otherNode == this) continue;
      
      // Calcular distancia entre centros actuales
      final distance = (position - otherNode.position).length;
      // Si la distancia es menor que la suma de los radios, hay colisión
      final minDistance = nodeRadius * 2;
      if (distance < minDistance) {
        return otherNode;
      }
    }
    return null;
  }
  
  // Manejar colisión: cambiar dirección de ambos círculos
  void _handleCollision(SecurityNode otherNode) {
    // Generar nuevos objetivos aleatorios para ambos círculos
    _changeDirection();
    
    // También cambiar la dirección del otro nodo
    otherNode._changeDirection();
  }
  
  // Método público para cambiar la dirección del nodo (usado en colisiones)
  void _changeDirection() {
    _generateRandomTarget();
    _nextTargetPosition = null;
    _nextDirectionArrow?.updateDirection(null);
  }
  
  // Intentar evitar colisión moviéndose en una dirección alternativa
  void _tryAvoidCollision(Vector2 originalNewPosition, double dt) {
    final moveDistance = moveSpeed * dt;
    // Intentar varias direcciones alternativas
    final angles = [45.0, -45.0, 90.0, -90.0, 135.0, -135.0];
    for (final angleDeg in angles) {
      final angleRad = angleDeg * (pi / 180.0);
      final alternativeDirection = Vector2(cos(angleRad), sin(angleRad));
      final alternativePosition = position + alternativeDirection * moveDistance;
      
      // Verificar límites de la pantalla
      final gameSize = game.size;
      if (alternativePosition.x < nodeRadius || 
          alternativePosition.x > gameSize.x - nodeRadius ||
          alternativePosition.y < nodeRadius || 
          alternativePosition.y > gameSize.y - nodeRadius) {
        continue;
      }
      
      // Si esta dirección no causa colisión, usarla
      if (!_wouldCollideWithOtherNodes(alternativePosition)) {
        position.setFrom(alternativePosition);
        return;
      }
    }
    // Si ninguna dirección funciona, simplemente no moverse este frame
  }
  
  void _generateRandomTarget() {
    final gameSize = game.size;
    Vector2 newTarget;
    int attempts = 0;
    const maxAttempts = 50;
    
    // Intentar generar un objetivo que no cause colisión
    do {
      newTarget = Vector2(
        _random.nextDouble() * (gameSize.x - nodeRadius * 2) + nodeRadius,
        _random.nextDouble() * (gameSize.y - nodeRadius * 2) + nodeRadius,
      );
      attempts++;
    } while (_wouldCollideWithOtherNodes(newTarget) && attempts < maxAttempts);
    
    _targetPosition = newTarget;
  }
  
  void _generateNextTarget() {
    final gameSize = game.size;
    Vector2 newTarget;
    int attempts = 0;
    const maxAttempts = 50;
    
    // Intentar generar un objetivo que no cause colisión
    do {
      newTarget = Vector2(
        _random.nextDouble() * (gameSize.x - nodeRadius * 2) + nodeRadius,
        _random.nextDouble() * (gameSize.y - nodeRadius * 2) + nodeRadius,
      );
      attempts++;
    } while (_wouldCollideWithOtherNodes(newTarget) && attempts < maxAttempts);
    
    _nextTargetPosition = newTarget;
  }

  void _setState(NodeState newState, {bool triggerGameOver = false}) {
    if (_state == newState) return;

    _state = newState;
    _updateColor();
    
    // Actualizar la flecha según el estado
    if (_directionArrow != null) {
      if (newState == NodeState.active && _targetPosition != null) {
        final direction = _targetPosition! - position;
        _directionArrow!.updateDirection(direction);
      } else {
        _directionArrow!.updateDirection(null);
      }
    }

    if (newState == NodeState.fail) {
      _targetPosition = null;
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

  void _renderArrow(Canvas canvas, DirectionArrow? arrow, Color color) {
    if (arrow == null || arrow._direction == null || arrow._direction!.length < 0.1) return;
    
    // Guardar el estado del canvas
    canvas.save();
    
    // Normalizar la dirección
    final normalizedDir = arrow._direction!.normalized();
    
    // Calcular la posición justo fuera del borde del círculo en la dirección de movimiento
    // position es el centro del círculo (porque anchor: Anchor.center)
    // Añadimos un pequeño margen (5 píxeles) para que la flecha esté ligeramente fuera
    final margin = 5.0;
    final arrowPosition = Vector2(
      position.x + (nodeRadius + margin) * normalizedDir.x,
      position.y + (nodeRadius + margin) * normalizedDir.y,
    );
    
    // Transformar al borde del círculo en la dirección de movimiento
    canvas.translate(arrowPosition.x, arrowPosition.y);
    
    // Calcular el ángulo
    final angle = atan2(normalizedDir.y, normalizedDir.x);
    
    // Rotar para que la flecha apunte en la dirección de movimiento
    canvas.rotate(angle);
    
    // Trasladar ligeramente hacia atrás para que la base de la flecha toque el borde
    // La base del triángulo está aproximadamente a arrowSize * 0.35 desde el centro del triángulo
    canvas.translate(-DirectionArrow.arrowSize * 0.35, 0);
    
    // Dibujar el triángulo (flecha)
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    
    final path = Path();
    // Triángulo con la base en (0,0) y la punta hacia afuera
    path.moveTo(DirectionArrow.arrowSize, 0); // Punta (hacia afuera)
    path.lineTo(0, -DirectionArrow.arrowSize * 0.6); // Base superior (en el borde)
    path.lineTo(0, DirectionArrow.arrowSize * 0.6); // Base inferior (en el borde)
    path.close();
    
    canvas.drawPath(path, paint);
    
    // Restaurar el estado del canvas
    canvas.restore();
  }

  @override
  void renderTree(Canvas canvas) {
    // Renderizar el círculo primero usando renderTree
    super.renderTree(canvas);
    
    // Renderizar la flecha roja de la siguiente dirección primero (debajo de la blanca)
    _renderArrow(canvas, _nextDirectionArrow, Colors.red);
    
    // Renderizar la flecha blanca de la dirección actual (encima)
    _renderArrow(canvas, _directionArrow, Colors.black);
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
        print('DEBUG: Toque dentro del círculo, activando. global: $_globalTouchPosition, offset: $_touchOffsetFromCenter');
        // Guardar la posición inicial cuando se activa
        _initialPosition = position.clone();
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
    _targetPosition = null;
    _nextTargetPosition = null;
    _globalTouchPosition = null;
    _touchOffsetFromCenter = null;
    _isTouching = false;
    _hasStartedMoving = false;
    _initialPosition = null;
    if (_directionArrow != null) {
      _directionArrow!.updateDirection(null);
    }
    if (_nextDirectionArrow != null) {
      _nextDirectionArrow!.updateDirection(null);
    }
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

class FingerLockGame extends FlameGame with HasGameReference {
  final List<SecurityNode> _securityNodes = [];
  GameOverText? _gameOverText;
  RestartButton? _restartButton;
  TouchDebugLine? _touchDebugLine;
  Vector2? _currentTouchPosition;
  
  // Número de círculos - fácilmente configurable
  static const int numberOfCircles = 2;
  
  // Colores del Twister (se reutilizan si hay más círculos que colores)
  static const List<Color> _twisterColors = [
    Colors.red,
    Colors.yellow,
    Colors.blue,
    Colors.green,
  ];

  @override
  Color backgroundColor() => Colors.white;
  
  Vector2? get currentTouchPosition => _currentTouchPosition;
  
  void updateTouchPosition(Vector2? position) {
    _currentTouchPosition = position;
    // Ya no necesitamos notificar a los nodos desde aquí
    // Cada nodo rastrea su propio toque a través de sus eventos
  }
  
  // Verificar si todos los nodos están siendo presionados
  bool canNodesMove() {
    if (_securityNodes.isEmpty) return false;
    // Todos los nodos deben estar en estado active
    return _securityNodes.every((node) => node.state == NodeState.active);
  }
  
  // Obtener todos los nodos de seguridad (para verificación de colisiones)
  List<SecurityNode> getAllSecurityNodes() {
    return _securityNodes;
  }
  
  // Generar posiciones para los círculos distribuidas en la pantalla
  List<Vector2> _generateCirclePositions(int count, Vector2 gameSize) {
    final positions = <Vector2>[];
    
    if (count == 1) {
      // Un solo círculo en el centro
      positions.add(gameSize / 2);
    } else if (count == 2) {
      // Dos círculos: izquierda y derecha
      positions.add(Vector2(gameSize.x * 0.3, gameSize.y / 2));
      positions.add(Vector2(gameSize.x * 0.7, gameSize.y / 2));
    } else if (count == 3) {
      // Tres círculos: triángulo
      positions.add(Vector2(gameSize.x / 2, gameSize.y * 0.25));
      positions.add(Vector2(gameSize.x * 0.25, gameSize.y * 0.75));
      positions.add(Vector2(gameSize.x * 0.75, gameSize.y * 0.75));
    } else if (count == 4) {
      // Cuatro círculos: esquinas
      positions.add(Vector2(gameSize.x * 0.3, gameSize.y * 0.3));
      positions.add(Vector2(gameSize.x * 0.7, gameSize.y * 0.3));
      positions.add(Vector2(gameSize.x * 0.3, gameSize.y * 0.7));
      positions.add(Vector2(gameSize.x * 0.7, gameSize.y * 0.7));
    } else {
      // Para más de 4 círculos, distribuirlos en una cuadrícula
      final cols = (count / 2).ceil();
      final rows = (count / cols).ceil();
      final marginX = gameSize.x * 0.15;
      final marginY = gameSize.y * 0.15;
      final spacingX = (gameSize.x - 2 * marginX) / (cols - 1);
      final spacingY = (gameSize.y - 2 * marginY) / (rows - 1);
      
      for (int i = 0; i < count; i++) {
        final col = i % cols;
        final row = i ~/ cols;
        positions.add(Vector2(
          marginX + col * spacingX,
          marginY + row * spacingY,
        ));
      }
    }
    
    return positions;
  }
  
  // Obtener color para un círculo (reutiliza colores si hay más círculos que colores)
  Color _getColorForCircle(int index) {
    return _twisterColors[index % _twisterColors.length];
  }

  @override
  Future<void> onLoad() async {
    await super.onLoad();
    
    // Agregar componente para rastrear todos los toques globalmente PRIMERO
    // Esto asegura que esté en el fondo y no intercepte eventos de otros componentes
    add(GlobalTouchTracker());
    
    // Crear múltiples nodos de seguridad con colores del Twister
    // Distribuirlos en la pantalla según el número configurado
    final gameSize = size;
    final positions = _generateCirclePositions(numberOfCircles, gameSize);
    
    for (int i = 0; i < numberOfCircles; i++) {
      final node = SecurityNode(
        position: positions[i],
        color: _getColorForCircle(i),
      );
      _securityNodes.add(node);
      add(node);
    }
    
    // Crear el texto de Game Over
    _gameOverText = GameOverText();
    add(_gameOverText!);
    
    // Crear el botón de reinicio en la esquina superior izquierda
    _restartButton = RestartButton();
    add(_restartButton!);
    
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
    // Re-posicionar los nodos si están inicializados
    if (_securityNodes.isNotEmpty) {
      final positions = _generateCirclePositions(_securityNodes.length, size);
      for (int i = 0; i < _securityNodes.length && i < positions.length; i++) {
        _securityNodes[i].position = positions[i];
      }
    }
    // Re-centrar el texto de Game Over
    if (_gameOverText != null) {
      _gameOverText!.position = size / 2;
    }
    // Re-posicionar el botón de reinicio en la esquina inferior
    if (_restartButton != null) {
      _restartButton!.position = Vector2(20, size.y - 20);
    }
  }

  void onGameOver() {
    _gameOverText?.show();
  }

  void resetGame() {
    for (final node in _securityNodes) {
      node.reset();
    }
    _gameOverText?.hide();
    _touchDebugLine?.clear();
  }
}

