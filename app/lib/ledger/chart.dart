/// طرح حساب پیش‌فرض (درختی: گروه ← کل ← معین).
///
/// کاربر عادی هیچ‌کدام را نمی‌بیند؛ موتور با [SysAccount] به آن‌ها اشاره
/// می‌کند. در «حالت حسابدار» می‌شود زیر هر حساب، حساب معین تازه ساخت
/// (مثلاً چند صندوق، چند بانک، دسته‌های هزینه دلخواه).
library;

enum AccountType {
  asset('دارایی'),
  liability('بدهی'),
  equity('سرمایه'),
  income('درآمد'),
  expense('هزینه');

  const AccountType(this.label);
  final String label;

  /// مانده عادی بدهکار است (دارایی و هزینه).
  bool get debitNormal => this == asset || this == expense;
}

enum SysAccount {
  // ── گروه‌ها
  assets('1', 'دارایی‌ها', AccountType.asset),
  liabilities('2', 'بدهی‌ها', AccountType.liability),
  equity('3', 'حقوق صاحبان سرمایه', AccountType.equity),
  incomes('4', 'درآمدها', AccountType.income),
  costOfSales('5', 'بهای تمام‌شده', AccountType.expense),
  expenses('6', 'هزینه‌ها', AccountType.expense),

  // ── دارایی‌ها
  cash('1101', 'صندوق', AccountType.asset, assets),
  bank('1102', 'بانک', AccountType.asset, assets),
  receivables('1103', 'حساب‌های دریافتنی', AccountType.asset, assets),
  notesReceivable(
    '1104',
    'اسناد دریافتنی (چک‌های در دست)',
    AccountType.asset,
    assets,
  ),
  chequesInCollection('1105', 'اسناد در جریان وصول', AccountType.asset, assets),
  inventory('1106', 'موجودی کالا', AccountType.asset, assets),
  vatReceivable(
    '1107',
    'مالیات بر ارزش افزوده خرید',
    AccountType.asset,
    assets,
  ),

  // ── بدهی‌ها
  payables('2101', 'حساب‌های پرداختنی', AccountType.liability, liabilities),
  notesPayable(
    '2102',
    'اسناد پرداختنی (چک‌های صادره)',
    AccountType.liability,
    liabilities,
  ),
  vatPayable(
    '2103',
    'مالیات بر ارزش افزوده فروش',
    AccountType.liability,
    liabilities,
  ),

  // ── سرمایه
  ownerEquity('3101', 'سرمایه', AccountType.equity, equity),
  drawings('3102', 'برداشت صاحب کار', AccountType.equity, equity),

  // ── درآمدها
  sales('4101', 'فروش کالا', AccountType.income, incomes),
  serviceIncome('4102', 'درآمد خدمات', AccountType.income, incomes),
  salesReturns('4103', 'برگشت از فروش', AccountType.income, incomes),
  salesDiscounts('4104', 'تخفیفات فروش', AccountType.income, incomes),
  additionsIncome(
    '4105',
    'اضافات فاکتور (حمل و ...)',
    AccountType.income,
    incomes,
  ),
  stockSurplus('4201', 'اضافات انبار', AccountType.income, incomes),
  otherIncome('4299', 'سایر درآمدها', AccountType.income, incomes),

  // ── بهای تمام‌شده
  cogs(
    '5101',
    'بهای تمام‌شده کالای فروش‌رفته',
    AccountType.expense,
    costOfSales,
  ),
  stockShortage('5102', 'کسری انبار', AccountType.expense, costOfSales),
  wastage('5103', 'ضایعات و مصرف داخلی', AccountType.expense, costOfSales),
  purchaseReturnDiff(
    '5104',
    'تفاوت برگشت از خرید',
    AccountType.expense,
    costOfSales,
  ),

  // ── هزینه‌ها
  rent('6101', 'اجاره', AccountType.expense, expenses),
  utilities('6102', 'آب، برق، گاز، تلفن', AccountType.expense, expenses),
  salaries('6103', 'حقوق و دستمزد', AccountType.expense, expenses),
  transport('6104', 'حمل و کرایه', AccountType.expense, expenses),
  bankFees('6105', 'کارمزد بانکی', AccountType.expense, expenses),
  boughtServices('6106', 'خدمات خریداری‌شده', AccountType.expense, expenses),
  otherExpense('6199', 'سایر هزینه‌ها', AccountType.expense, expenses);

  const SysAccount(this.code, this.title, this.type, [this.parent]);
  final String code;
  final String title;
  final AccountType type;
  final SysAccount? parent;

  bool get debitNormal => type.debitNormal;
  bool get isGroup => parent == null;

  /// شناسه ثابت روی همه دستگاه‌ها.
  String get id => 'sys:$name';
}

/// دسته‌های آماده «خرج کردم» — به زبان روزمره.
enum ExpenseCategory {
  rent('اجاره', SysAccount.rent),
  utilities('قبض‌ها', SysAccount.utilities),
  salaries('حقوق', SysAccount.salaries),
  transport('کرایه و حمل', SysAccount.transport),
  bankFees('کارمزد بانک', SysAccount.bankFees),
  other('سایر', SysAccount.otherExpense);

  const ExpenseCategory(this.label, this.account);
  final String label;
  final SysAccount account;
}

/// انبار پیش‌فرض؛ شناسه ثابت روی همه دستگاه‌ها.
const mainWarehouseId = 'wh:main';
