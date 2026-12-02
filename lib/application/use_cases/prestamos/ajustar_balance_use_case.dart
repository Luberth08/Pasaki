import '../../../core/domain/money.dart';
import '../../../domain/models/saldo_cuenta.dart';
import '../../../domain/repositories/prestamo_repository.dart';

enum DestinoAjuste {
  capital('Capital'),
  interes('Interés');

  final String etiqueta;
  const DestinoAjuste(this.etiqueta);
}

enum SentidoAjuste {
  incrementar('Incrementar (+)'),
  disminuir('Disminuir (-)');

  final String etiqueta;
  const SentidoAjuste(this.etiqueta);
}

/// Caso de Uso: Registrar un movimiento manual de ajuste de balance a Capital o a Interés.
class AjustarBalanceUseCase {
  final IPrestamoRepository prestamoRepository;

  const AjustarBalanceUseCase(this.prestamoRepository);

  Future<SaldoCuenta> execute({
    required int prestamoId,
    required DestinoAjuste destino,
    required SentidoAjuste sentido,
    required Money monto,
    required String motivo,
    DateTime? fecha,
  }) async {
    if (monto.isNegative || monto.isZero) {
      throw ArgumentError('El monto del ajuste debe ser mayor a 0 Bs.');
    }

    if (motivo.trim().isEmpty) {
      throw ArgumentError('Debe ingresar un motivo obligatorio para el ajuste.');
    }

    final prestamo = await prestamoRepository.obtenerPorId(prestamoId);
    if (prestamo == null) {
      throw StateError('El préstamo con ID $prestamoId no existe.');
    }

    if (!prestamo.isActivo) {
      throw StateError('No se pueden realizar ajustes en un préstamo ${prestamo.estado}.');
    }

    final saldoActual = prestamo.saldoActual;
    Money nuevoCapital = saldoActual.saldoCapital;
    Money nuevoInteres = saldoActual.saldoInteres;
    Money? debe;
    Money? haber;

    if (destino == DestinoAjuste.capital) {
      if (sentido == SentidoAjuste.incrementar) {
        nuevoCapital = saldoActual.saldoCapital + monto;
        debe = monto;
      } else {
        if (monto > saldoActual.saldoCapital) {
          throw ArgumentError(
            'El monto a disminuir (${monto.formatBs()}) no puede ser mayor al capital actual (${saldoActual.saldoCapital.formatBs()}).',
          );
        }
        nuevoCapital = saldoActual.saldoCapital - monto;
        haber = monto;
      }
    } else {
      // Ajuste a Interés
      if (sentido == SentidoAjuste.incrementar) {
        nuevoInteres = saldoActual.saldoInteres + monto;
        debe = monto;
      } else {
        if (monto > saldoActual.saldoInteres) {
          throw ArgumentError(
            'El monto a disminuir (${monto.formatBs()}) no puede ser mayor al interés acumulado (${saldoActual.saldoInteres.formatBs()}).',
          );
        }
        nuevoInteres = saldoActual.saldoInteres - monto;
        haber = monto;
      }
    }

    final nuevoSaldo = SaldoCuenta(
      saldoCapital: nuevoCapital,
      saldoInteres: nuevoInteres,
    );

    final fechaOperacion = (fecha ?? DateTime.now()).millisecondsSinceEpoch;
    final prefijoSigno = sentido == SentidoAjuste.incrementar ? '+' : '-';
    final detalle = 'Ajuste a ${destino.etiqueta} ($prefijoSigno${monto.formatBs()}): ${motivo.trim()}';

    await prestamoRepository.registrarAjusteTransaccional(
      prestamoId: prestamoId,
      nuevoSaldo: nuevoSaldo,
      detalle: detalle,
      debe: debe,
      haber: haber,
      fecha: fechaOperacion,
    );

    return nuevoSaldo;
  }
}
