/// Tipos de transacciones registradas en el libro contable (Ledger) del préstamo.
enum TipoMovimiento {
  desembolso('Desembolso'),
  interesGenerado('Interés Generado'),
  pago('Pago'),
  condonacion('Condonación'),
  reestructuracion('Reestructuración'),
  capitalizacion('Capitalización'),
  congelacion('Congelación'),
  descongelacion('Descongelación'),
  ajuste('Ajuste');

  final String etiqueta;
  const TipoMovimiento(this.etiqueta);
}
