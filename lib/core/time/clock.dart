/// Source de temps injectable, pour des tests déterministes.
abstract interface class Clock {
  DateTime now();
}

/// Horloge système, toujours en UTC pour la base et la synchro.
class SystemClock implements Clock {
  const SystemClock();

  @override
  DateTime now() => DateTime.now().toUtc();
}

/// Horloge figée, utilisée dans les tests.
class FixedClock implements Clock {
  FixedClock(this.current);

  DateTime current;

  @override
  DateTime now() => current;
}
