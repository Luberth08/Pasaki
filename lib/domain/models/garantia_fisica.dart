import '../../core/domain/money.dart';

enum EstadoGarantiaFisica {
  enCustodia('en_custodia', 'En Custodia'),
  devuelta('devuelta', 'Devuelta'),
  ejecutada('ejecutada', 'Ejecutada');

  final String codigo;
  final String etiqueta;

  const EstadoGarantiaFisica(this.codigo, this.etiqueta);

  static EstadoGarantiaFisica fromCodigo(String codigo) {
    if (codigo == 'pendiente' || codigo == 'en_custodia') return EstadoGarantiaFisica.enCustodia;
    return EstadoGarantiaFisica.values.firstWhere(
      (e) => e.codigo == codigo,
      orElse: () => EstadoGarantiaFisica.enCustodia,
    );
  }
}

enum TipoGarantiaFisica {
  tarjetaDebito('tarjeta_debito', 'Tarjeta de Débito'),
  documento('documento', 'Documento / Cédula / Factura'),
  electrodomestico('electrodomestico', 'Electrodoméstico / Línea Blanca'),
  vehiculo('vehiculo', 'Vehículo / Moto / Bicicleta'),
  joya('joya', 'Joya / Oro'),
  herramienta('herramienta', 'Herramienta / Maquinaria'),
  otro('otro', 'Otro');

  final String codigo;
  final String etiqueta;

  const TipoGarantiaFisica(this.codigo, this.etiqueta);

  static TipoGarantiaFisica fromCodigo(String codigo) {
    return TipoGarantiaFisica.values.firstWhere(
      (e) => e.codigo == codigo,
      orElse: () => TipoGarantiaFisica.otro,
    );
  }
}

class GarantiaFisica {
  final int? id;
  final int prestamoId;
  final TipoGarantiaFisica tipo;
  final String descripcion;
  final Money? valorEstimado;
  final EstadoGarantiaFisica estado;
  final int fechaRecepcion;
  final int? fechaDevolucion;
  final String? notas;
  final int createdAt;
  final int updatedAt;

  const GarantiaFisica({
    this.id,
    required this.prestamoId,
    required this.tipo,
    required this.descripcion,
    this.valorEstimado,
    this.estado = EstadoGarantiaFisica.enCustodia,
    required this.fechaRecepcion,
    this.fechaDevolucion,
    this.notas,
    required this.createdAt,
    required this.updatedAt,
  });

  bool get estaEnCustodia => estado == EstadoGarantiaFisica.enCustodia;
  bool get estaDevuelta => estado == EstadoGarantiaFisica.devuelta;
  bool get estaEjecutada => estado == EstadoGarantiaFisica.ejecutada;

  GarantiaFisica copyWith({
    int? id,
    int? prestamoId,
    TipoGarantiaFisica? tipo,
    String? descripcion,
    Money? valorEstimado,
    EstadoGarantiaFisica? estado,
    int? fechaRecepcion,
    int? fechaDevolucion,
    String? notas,
    int? createdAt,
    int? updatedAt,
  }) {
    return GarantiaFisica(
      id: id ?? this.id,
      prestamoId: prestamoId ?? this.prestamoId,
      tipo: tipo ?? this.tipo,
      descripcion: descripcion ?? this.descripcion,
      valorEstimado: valorEstimado ?? this.valorEstimado,
      estado: estado ?? this.estado,
      fechaRecepcion: fechaRecepcion ?? this.fechaRecepcion,
      fechaDevolucion: fechaDevolucion ?? this.fechaDevolucion,
      notas: notas ?? this.notas,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      'prestamo_id': prestamoId,
      'tipo': tipo.codigo,
      'descripcion': descripcion,
      'valor_estimado_cents': valorEstimado?.cents,
      'estado': estado.codigo,
      'fecha_recepcion': fechaRecepcion,
      'fecha_devolucion': fechaDevolucion,
      'notas': notas,
      'created_at': createdAt,
      'updated_at': updatedAt,
    };
  }

  factory GarantiaFisica.fromMap(Map<String, dynamic> map) {
    final createdAt = map['created_at'] as int;
    return GarantiaFisica(
      id: map['id'] as int?,
      prestamoId: map['prestamo_id'] as int,
      tipo: TipoGarantiaFisica.fromCodigo(map['tipo'] as String? ?? 'otro'),
      descripcion: map['descripcion'] as String,
      valorEstimado: map['valor_estimado_cents'] != null
          ? Money.fromCents(map['valor_estimado_cents'] as int)
          : null,
      estado: EstadoGarantiaFisica.fromCodigo(map['estado'] as String),
      fechaRecepcion: (map['fecha_recepcion'] as int?) ?? createdAt,
      fechaDevolucion: map['fecha_devolucion'] as int?,
      notas: map['notas'] as String?,
      createdAt: createdAt,
      updatedAt: map['updated_at'] as int,
    );
  }
}
