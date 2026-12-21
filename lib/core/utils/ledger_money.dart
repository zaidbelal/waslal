String ledgerMoney(num value) {
  final fixed = value.abs().toStringAsFixed(2).split('.');
  final integer = fixed.first
      .replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},');
  return '${value < 0 ? "-" : ""}$integer${fixed.last == "00" ? "" : ".${fixed.last}"}';
}

String accountBalance(num balance) => balance == 0
    ? 'مسوّى'
    : "${balance < 0 ? 'له' : 'عليه'} ${ledgerMoney(balance.abs())} ر.ي";
