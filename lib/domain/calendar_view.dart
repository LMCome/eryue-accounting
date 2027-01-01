import '../core/formatters.dart';
import '../data/database.dart';

class CalendarDaySummary {
  const CalendarDaySummary({
    required this.date,
    required this.expenseCents,
    required this.incomeCents,
    required this.expenseCount,
    required this.incomeCount,
  });

  final String date;
  final int expenseCents;
  final int incomeCents;
  final int expenseCount;
  final int incomeCount;

  bool get hasActivity => expenseCents > 0 || incomeCents > 0;
}

class CalendarMonthSummary {
  const CalendarMonthSummary({
    required this.month,
    required this.year,
    required this.monthNumber,
    required this.daysInMonth,
    required this.firstWeekday, // 1 = 周一 ... 7 = 周日
    required this.days,
    required this.totalExpenseCents,
    required this.totalIncomeCents,
  });

  final String month;
  final int year;
  final int monthNumber;
  final int daysInMonth;
  final int firstWeekday;
  final Map<String, CalendarDaySummary> days;
  final int totalExpenseCents;
  final int totalIncomeCents;
}

CalendarMonthSummary buildCalendarMonth({
  required String month,
  required List<TxRecord> transactions,
}) {
  final parts = month.split('-');
  final year = int.parse(parts[0]);
  final monthNumber = int.parse(parts[1]);
  final first = DateTime(year, monthNumber, 1);
  final daysInMonth = DateTime(year, monthNumber + 1, 0).day;
  final firstWeekday = first.weekday;
  final days = <String, CalendarDaySummary>{};
  var totalExpense = 0;
  var totalIncome = 0;
  for (final tx in transactions) {
    if (tx.deletedAt != null) continue;
    if (!tx.occurredDate.startsWith('$month-')) continue;
    if (tx.type != 'EXPENSE' && tx.type != 'INCOME') continue;
    final date = tx.occurredDate;
    final prev = days[date];
    final expense = (prev?.expenseCents ?? 0) + (tx.type == 'EXPENSE' ? tx.amountCents : 0);
    final income = (prev?.incomeCents ?? 0) + (tx.type == 'INCOME' ? tx.amountCents : 0);
    final expenseCount = (prev?.expenseCount ?? 0) + (tx.type == 'EXPENSE' ? 1 : 0);
    final incomeCount = (prev?.incomeCount ?? 0) + (tx.type == 'INCOME' ? 1 : 0);
    days[date] = CalendarDaySummary(
      date: date,
      expenseCents: expense,
      incomeCents: income,
      expenseCount: expenseCount,
      incomeCount: incomeCount,
    );
    if (tx.type == 'EXPENSE') {
      totalExpense += tx.amountCents;
    } else {
      totalIncome += tx.amountCents;
    }
  }
  return CalendarMonthSummary(
    month: month,
    year: year,
    monthNumber: monthNumber,
    daysInMonth: daysInMonth,
    firstWeekday: firstWeekday,
    days: days,
    totalExpenseCents: totalExpense,
    totalIncomeCents: totalIncome,
  );
}

String compactYuan(int cents) {
  final yuan = cents / 100;
  if (yuan >= 10000) {
    return '${(yuan / 10000).toStringAsFixed(yuan >= 100000 ? 0 : 1)}万';
  }
  if (yuan >= 1000) {
    return '${(yuan / 1000).toStringAsFixed(1)}k';
  }
  if (cents % 100 == 0) return yuan.toStringAsFixed(0);
  return yuan.toStringAsFixed(1);
}

String calendarTitle(int year, int monthNumber) => '$year年$monthNumber月';

bool isSameMonth(String month, DateTime date) => formatMonth(date) == month;
