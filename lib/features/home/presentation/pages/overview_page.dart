import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../shared/providers/app_providers.dart';
import '../../../../shared/models/income_expense.dart';
import '../../../../shared/models/category.dart';
import 'package:uuid/uuid.dart';
import 'package:intl/intl.dart';
import 'package:flutter/services.dart';
import '../../../../shared/utils/formatters.dart';

/// ========= TRANG TỔNG QUAN (OVERVIEW PAGE) =========
/// Trang chính cho phép người dùng:
/// 1. Nhập giao dịch thu/chi mới (với ngày, ghi chú, số tiền, danh mục, tiền tệ)
/// 2. Xem tóm tắt tài chính (tổng thu, tổng chi, số còn lại)
/// 3. Xem danh sách giao dịch lọc thoe thời gian (Hôm nay/Tuần/Tháng/Năm)
///
/// KIẾN TRÚC:
/// - Phần 1: Header - Nút chọn loại (Thu/Chi) + Tóm tắt tài chính
/// - Phần 2: Form nhập giao dịch mới
/// - Phần 3: Danh sách "Thu chi gần đây" với bộ lọc thời gian
///
/// API INTEGRATION:
/// - Dữ liệu giao dịch gần đây được lấy từ endpoint:
///   GET /api/income-expense/history?range={day|week|month|year}
///   Response format: [{ date: "...", items: [...] }, ...]
/// - Dữ liệu danh mục được lưu trong Riverpod provider (categoriesProvider)
/// - Giao dịch mới được lưu bằng incomeExpensesProvider.addIncomeExpense()

class OverviewPage extends ConsumerStatefulWidget {
  const OverviewPage({super.key});

  @override
  ConsumerState<OverviewPage> createState() => _OverviewPageState();
}

class _OverviewPageState extends ConsumerState<OverviewPage> {
  // ========== BIẾN TRẠNG THÁI CHÍNH ==========
  // Lưu loại giao dịch hiện chọn (Thu hoặc Chi)
  IncomeExpenseType _selectedType = IncomeExpenseType.expense;

  // ID của danh mục được chọn trong form thêm giao dịch
  String? _selectedCategory;

  // Controller cho ô nhập số tiền
  final TextEditingController _amountController = TextEditingController();

  // Controller cho ô nhập ghi chú/mô tả giao dịch
  final TextEditingController _descriptionController = TextEditingController();

  // Tiền tệ hiện tại (VND, USD, EUR, LAK, etc)
  String _selectedCurrency = 'VND';

  // Ngày được chọn khi nhập giao dịch
  DateTime _selectedDate = DateTime.now();

  // Bộ lọc thời gian để hiển thị giao dịch gần đây (Hôm nay/Tuần/Tháng/Năm)
  String _selectedTimeFilter = 'Tháng này';

  /// Xây dựng các tham số lọc duyệt dữ liệu giao dịch
  /// Chuyển đổi bộ lọc thời gian thành khoảng từ-đến ngày cụ thể
  /// Chuyển đổi loại giao dịch thành mã (1=thu, 2=chi)
  /// Chuyển đổi tên bộ lọc thành format backend (day, week, month, year)
  /// Trả về map chứa: type, range, currency, fromDate, toDate
  Map<String, dynamic> _buildFilterParams() {
    DateTime now = DateTime.now();
    DateTime? fromDate;
    DateTime? toDate;

    switch (_selectedTimeFilter) {
      case 'Hôm nay':
        fromDate = DateTime(now.year, now.month, now.day);
        toDate = DateTime(now.year, now.month, now.day, 23, 59, 59);
        break;
      case 'Tuần này':
        final startOfWeek = DateTime(
          now.year,
          now.month,
          now.day,
        ).subtract(Duration(days: now.weekday - 1));
        final endOfWeek = startOfWeek.add(
          const Duration(days: 6, hours: 23, minutes: 59, seconds: 59),
        );
        fromDate = startOfWeek;
        toDate = endOfWeek;
        break;
      case 'Tháng này':
        fromDate = DateTime(now.year, now.month, 1);
        toDate = DateTime(now.year, now.month + 1, 0, 23, 59, 59);
        break;
      case 'Năm này':
        fromDate = DateTime(now.year, 1, 1);
        toDate = DateTime(now.year, 12, 31, 23, 59, 59);
        break;
      default:
        fromDate = DateTime(now.year, now.month, 1);
        toDate = DateTime(now.year, now.month + 1, 0, 23, 59, 59);
    }

    String backendRange;
    switch (_selectedTimeFilter) {
      case 'Hôm nay':
        backendRange = 'day';
        break;
      case 'Tuần này':
        backendRange = 'week';
        break;
      case 'Tháng này':
        backendRange = 'month';
        break;
      case 'Năm này':
        backendRange = 'year';
        break;
      default:
        backendRange = 'month';
    }

    return {
      'type': _selectedType == IncomeExpenseType.income ? 1 : 2,
      'range': backendRange,
      'currency': _selectedCurrency,
      'fromDate': fromDate,
      'toDate': toDate,
    };
  }

  @override
  void initState() {
    super.initState();
    // Khởi tạo giá trị mặc định cho ô số tiền
    _amountController.text = '0';

    // Đảm bảo danh mục được nạp vào bộ nhớ cache ngay khi vào trang
    // Điều này giúp app hoạt động tốt cả khi offline
    Future.microtask(() => ref.read(categoriesProvider.notifier).refresh());
  }

  @override
  void dispose() {
    // Giải phóng các controller khi widget bị destroy để tránh memory leak
    _amountController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // ========== PHẦN LẤY DỮ LIỆU ==========
    // Lấy danh sách danh mục từ provider
    final categories = ref.watch(categoriesProvider);

    // Chuyển đổi bộ lọc thời gian thành format mà backend yêu cầu (day, week, month, year)
    String backendRange;
    switch (_selectedTimeFilter) {
      case 'Hôm nay':
        backendRange = 'day';
        break;
      case 'Tuần này':
        backendRange = 'week';
        break;
      case 'Tháng này':
        backendRange = 'month';
        break;
      case 'Năm này':
        backendRange = 'year';
        break;
      default:
        backendRange = 'month';
    }

    // Lấy dữ liệu giao dịch gần đây từ API (theo khoảng thời gian)
    // Provider này sẽ gọi endpoint GET /api/income-expense/history?range={backendRange}
    final recentTransactions = ref.watch(
      incomeExpenseHistoryProvider(backendRange),
    );

    // Lọc danh mục theo loại được chọn (Thu hoặc Chi)
    final filteredCategories = categories
        .where((cat) => cat.type == _selectedType)
        .toList();

    // ========== TÍNH TOÁN THỐNG KÊ ==========
    // Tính tổng tiền thu vào, chi ra từ tất cả giao dịch trong groups
    final incomeExpenseSummary = recentTransactions.maybeWhen(
      data: (groups) {
        double income = 0;
        double expense = 0;
        for (final group in groups) {
          for (final transaction in group.items) {
            if (transaction.type == IncomeExpenseType.income) {
              income += transaction.amount;
            } else {
              expense += transaction.amount;
            }
          }
        }
        return {'income': income, 'expense': expense};
      },
      orElse: () => {'income': 0.0, 'expense': 0.0},
    );
    final totalIncome = (incomeExpenseSummary['income'] as num).toDouble();
    final totalExpense = (incomeExpenseSummary['expense'] as num).toDouble();
    final remaining = totalIncome - totalExpense;

    return Scaffold(
      backgroundColor: Colors.grey[50],
      body: SafeArea(
        child: SingleChildScrollView(
          child: Column(
            children: [
              // ========== PHẦN 1: HEADER - QUẢN LÝ THU CHI ==========
              // Hiển thị 2 nút chọn loại (Thu/Chi) và tóm tắt tài chính (Thu/Chi/Còn lại)
              Container(
                margin: const EdgeInsets.all(16),
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.grey.withOpacity(0.1),
                      spreadRadius: 1,
                      blurRadius: 10,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Tiêu đề chính
                    Text(
                      'QUẢN LÝ THU CHI',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: Colors.pink[400],
                      ),
                    ),
                    const SizedBox(height: 20),

                    // Nội dung chính
                    Row(
                      children: [
                        // Bên trái - Nút chọn loại
                        Expanded(
                          flex: 2,
                          child: Column(
                            children: [
                              _buildTypeButton(
                                'Khoản Thu',
                                _selectedType == IncomeExpenseType.income,
                                Colors.green,
                                () => setState(
                                  () =>
                                      _selectedType = IncomeExpenseType.income,
                                ),
                              ),
                              const SizedBox(height: 12),
                              _buildTypeButton(
                                'Khoản Chi',
                                _selectedType == IncomeExpenseType.expense,
                                Colors.red,
                                () => setState(
                                  () =>
                                      _selectedType = IncomeExpenseType.expense,
                                ),
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(width: 20),

                        // Bên phải - Tóm tắt tài chính
                        Expanded(
                          flex: 3,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                _selectedTimeFilter,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Colors.pink[400],
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              const SizedBox(height: 12),

                              // Thu nhập
                              Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  Text(
                                    'Thu: ${_formatSummaryCurrency(totalIncome, _selectedCurrency)}',
                                    style: TextStyle(
                                      color: Colors.green,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Icon(
                                    Icons.account_balance_wallet,
                                    color: Colors.green,
                                    size: 20,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),

                              // Chi tiêu
                              Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  Text(
                                    'Chi: ${_formatSummaryCurrency(totalExpense, _selectedCurrency)}',
                                    style: TextStyle(
                                      color: Colors.red,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Icon(
                                    Icons.shopping_cart,
                                    color: Colors.red,
                                    size: 20,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),

                              // Còn lại
                              Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  Text(
                                    'Còn: ${_formatSummaryCurrency(remaining, _selectedCurrency)}',
                                    style: TextStyle(
                                      color: Colors.orange,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Icon(
                                    Icons.savings,
                                    color: Colors.orange,
                                    size: 20,
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              // ========== PHẦN 2: FORM NHẬP THU CHI ==========
              // Form để người dùng nhập:
              // - Ngày: chọn từ date picker
              // - Ghi chú: mô tả khoản thu/chi
              // - Số tiền: nhập số với định dạng (hỗ trợ phân cách hàng nghìn)
              // - Danh mục: chọn từ danh sách hoặc thêm mới
              // - Nút "Thêm khoản thu/chi": lưu giao dịch vào DB
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 16),
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.grey.withOpacity(0.1),
                      spreadRadius: 1,
                      blurRadius: 10,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Tiêu đề form
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: _selectedType == IncomeExpenseType.income
                                ? Colors.green
                                : Colors.red,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Icon(
                            _selectedType == IncomeExpenseType.income
                                ? Icons.add
                                : Icons.remove,
                            color: Colors.white,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          _selectedType == IncomeExpenseType.income
                              ? 'Tạo khoản thu'
                              : 'Tạo khoản chi',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: _selectedType == IncomeExpenseType.income
                                ? Colors.green
                                : Colors.red,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),

                    // Ngày
                    _buildInputField(
                      'Ngày:',
                      '${_selectedDate.day}/${_selectedDate.month}/${_selectedDate.year}',
                      onTap: _selectDate,
                    ),
                    const SizedBox(height: 16),

                    // Ghi chú
                    _buildInputField(
                      'Ghi chú :',
                      'Mô tả khoản ${_selectedType == IncomeExpenseType.income ? 'thu' : 'chi'}...',
                      controller: _descriptionController,
                      keyboardType: TextInputType.text,
                    ),
                    const SizedBox(height: 16),

                    // Số tiền
                    _buildInputField(
                      'Số tiền:',
                      '0',
                      controller: _amountController,
                      keyboardType: TextInputType.number,
                      suffix: _buildCurrencyDropdown(),
                    ),
                    const SizedBox(height: 20),

                    if (filteredCategories.isNotEmpty)
                      Container(
                        margin: const EdgeInsets.symmetric(vertical: 8),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.grey.shade200,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: Colors.grey.shade400),
                        ),
                        child: SizedBox(
                          height: 72,
                          child: ListView.builder(
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            itemCount: filteredCategories.length + 1,
                            itemBuilder: (context, index) {
                              if (index == filteredCategories.length) {
                                return Container(
                                  margin: const EdgeInsets.only(right: 10),
                                  child: InkWell(
                                    onTap: _showAddCategoryDialog,
                                    borderRadius: BorderRadius.circular(18),
                                    child: Container(
                                      height: 52,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.pink[300],
                                        borderRadius: BorderRadius.circular(18),
                                      ),
                                      child: Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: const [
                                          Icon(
                                            Icons.add,
                                            color: Colors.white,
                                            size: 18,
                                          ),
                                          SizedBox(width: 6),
                                          Text(
                                            'Thêm mới',
                                            style: TextStyle(
                                              color: Colors.white,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              }

                              final category = filteredCategories[index];
                              final isSelected =
                                  _selectedCategory == category.id;
                              final categoryColor =
                                  category.type == IncomeExpenseType.income
                                  ? const Color(0xFF4CAF50)
                                  : const Color(0xFFF44336);

                              return Container(
                                margin: const EdgeInsets.only(right: 10),
                                child: InkWell(
                                  onTap: () {
                                    setState(() {
                                      _selectedCategory = isSelected
                                          ? null
                                          : category.id;
                                    });
                                  },
                                  borderRadius: BorderRadius.circular(16),
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 180),
                                    height: 52,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isSelected
                                          ? categoryColor
                                          : Colors.white,
                                      borderRadius: BorderRadius.circular(16),
                                      border: Border.all(
                                        color: isSelected
                                            ? categoryColor
                                            : Colors.grey.shade300,
                                        width: isSelected ? 2 : 1,
                                      ),
                                      boxShadow: isSelected
                                          ? [
                                              BoxShadow(
                                                color: categoryColor
                                                    .withOpacity(0.3),
                                                blurRadius: 8,
                                                offset: const Offset(0, 2),
                                              ),
                                            ]
                                          : null,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          category.icon ?? '📁',
                                          style: const TextStyle(fontSize: 18),
                                        ),
                                        const SizedBox(width: 6),
                                        ConstrainedBox(
                                          constraints: const BoxConstraints(
                                            maxWidth: 90,
                                          ),
                                          child: Text(
                                            category.text ?? 'Không tên',
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: isSelected
                                                  ? FontWeight.w600
                                                  : FontWeight.w500,
                                              color: isSelected
                                                  ? Colors.white
                                                  : Colors.grey[800],
                                            ),
                                            overflow: TextOverflow.ellipsis,
                                            maxLines: 1,
                                            textAlign: TextAlign.center,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      )
                    else
                      Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: Colors.grey[50],
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.grey[300]!),
                        ),
                        child: Center(
                          child: Text(
                            'Chưa có danh mục nào cho ${_selectedType == IncomeExpenseType.income ? 'thu nhập' : 'chi tiêu'}',
                            style: TextStyle(color: Colors.grey[600]),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),

                    const SizedBox(height: 20),

                    // Nút thêm giao dịch
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: ElevatedButton(
                        onPressed: _selectedCategory != null
                            ? _addTransaction
                            : null,
                        style: ElevatedButton.styleFrom(
                          backgroundColor:
                              _selectedType == IncomeExpenseType.income
                              ? Colors.green
                              : Colors.red[400],
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              _selectedType == IncomeExpenseType.income
                                  ? Icons.add
                                  : Icons.remove,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              _selectedType == IncomeExpenseType.income
                                  ? 'Thêm khoản thu'
                                  : 'Thêm khoản chi',
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // ========== PHẦN 3: DANH SÁCH THU CHI GẦN ĐÂY ==========
              // Hiển thị 5 giao dịch gần nhất theo bộ lọc thời gian
              // Bao gồm: Icon danh mục + Tên giao dịch + Ngày tháng + Số tiền
              // Có dropdown để chọn bộ lọc thời gian (Hôm nay/Tuần/Tháng/Năm)
              Container(
                margin: const EdgeInsets.all(16),
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.grey.withOpacity(0.1),
                      spreadRadius: 1,
                      blurRadius: 10,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Tiêu đề phần danh sách
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.history,
                              color: Colors.pink[400],
                              size: 24,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Thu chi gần đây',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: Colors.grey[800],
                              ),
                            ),
                          ],
                        ),
                        Row(
                          children: [
                            Icon(
                              Icons.keyboard_arrow_up,
                              color: Colors.pink[400],
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            GestureDetector(
                              onTap: () => _showTimeFilterDialog(context),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.grey[100],
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(color: Colors.grey[300]!),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      _selectedTimeFilter,
                                      style: TextStyle(
                                        color: Colors.grey[700],
                                        fontSize: 12,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Icon(
                                      Icons.keyboard_arrow_down,
                                      color: Colors.grey[600],
                                      size: 16,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),

                    // Danh sách giao dịch grouped by date
                    recentTransactions.when(
                      data: (groups) {
                        if (groups.isEmpty) {
                          return Container(
                            padding: const EdgeInsets.all(20),
                            decoration: BoxDecoration(
                              color: Colors.grey[50],
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: Colors.grey[300]!),
                            ),
                            child: Center(
                              child: Column(
                                children: [
                                  Icon(
                                    Icons.receipt_long,
                                    size: 48,
                                    color: Colors.grey[400],
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    'Chưa có giao dịch nào',
                                    style: TextStyle(
                                      color: Colors.grey[600],
                                      fontSize: 16,
                                    ),
                                    textAlign: TextAlign.center,
                                  ),
                                ],
                              ),
                            ),
                          );
                        }

                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: groups
                              .map((group) => _buildTransactionGroup(group))
                              .toList(),
                        );
                      },
                      loading: () => Center(child: CircularProgressIndicator()),
                      error: (_, __) => Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: Colors.grey[50],
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.grey[300]!),
                        ),
                        child: Center(
                          child: Text(
                            'Lỗi khi tải dữ liệu',
                            style: TextStyle(color: Colors.grey[600]),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }

  /// Tạo nút chọn loại (Thu/Chi)
  /// - text: nhãn hiển thị
  /// - isSelected: có được chọn hay không
  /// - color: màu sắc của nút (xanh cho Thu, đỏ cho Chi)
  /// - onTap: hàm callback khi nhấn
  Widget _buildTypeButton(
    String text,
    bool isSelected,
    Color color,
    VoidCallback onTap,
  ) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 40,
        decoration: BoxDecoration(
          color: isSelected ? color : Colors.grey[200],
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isSelected ? color : Colors.grey[300]!,
            width: isSelected ? 2 : 1,
          ),
        ),
        child: Center(
          child: Text(
            text,
            style: TextStyle(
              color: isSelected ? Colors.white : Colors.grey[600],
              fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
            ),
          ),
        ),
      ),
    );
  }

  /// Tạo trường nhập liệu thách chứa label, ô input và suffix tùy chọn
  /// - label: tiêu đề trường nhập (ví dụ: "Ngày:", "Số tiền:")
  /// - hint: gợi ý hiển thị trong ô nhập
  /// - icon: icon tùy chọn bên trái ô nhập
  /// - controller: bộ điều khiển text (cho TextField)
  /// - keyboardType: loại bàn phím (text, number, etc)
  /// - suffix: widget tùy chọn bên phải (ví dụ: dropdown tiền tệ)
  /// - onTap: hàm callback khi nhấn (thường dùng cho date picker)
  Widget _buildInputField(
    String label,
    String hint, {
    IconData? icon,
    TextEditingController? controller,
    TextInputType? keyboardType,
    Widget? suffix,
    VoidCallback? onTap,
  }) {
    return Row(
      children: [
        // Label
        SizedBox(
          width: 80, // Tăng độ rộng label để cân đối hơn
          child: Text(
            label,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w500,
              color: Colors.grey[700],
            ),
          ),
        ),

        // Input field
        Expanded(
          child: GestureDetector(
            onTap: onTap,
            child: Container(
              height: 50, // Cố định chiều cao cho tất cả input
              width: double.infinity, // Đảm bảo chiều rộng đầy đủ
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: Colors.grey[50],
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.grey[300]!),
              ),
              child: Row(
                crossAxisAlignment:
                    CrossAxisAlignment.center, // Căn giữa theo chiều dọc
                children: [
                  if (icon != null) ...[
                    Icon(icon, color: Colors.grey[600], size: 20),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: controller != null
                        ? TextField(
                            controller: controller,
                            keyboardType: keyboardType,
                            maxLines: 1,
                            textCapitalization:
                                keyboardType == TextInputType.text
                                ? TextCapitalization.sentences
                                : TextCapitalization.none,
                            textInputAction: keyboardType == TextInputType.text
                                ? TextInputAction.done
                                : TextInputAction.next,
                            expands: false,
                            inputFormatters:
                                keyboardType == TextInputType.number
                                ? [
                                    FilteringTextInputFormatter.digitsOnly,
                                    ThousandsSeparatorInputFormatter(
                                      locale: 'vi_VN',
                                    ),
                                  ]
                                : null,
                            style: const TextStyle(color: Colors.black),
                            decoration: InputDecoration(
                              border: InputBorder.none,
                              hintText: keyboardType == TextInputType.text
                                  ? hint
                                  : '',
                              contentPadding: EdgeInsets.zero,
                              isDense: true,
                            ),
                          )
                        : Center(
                            // Căn giữa text hint
                            child: Text(
                              hint,
                              style: TextStyle(
                                color: Colors.grey[600],
                                fontSize: 16,
                              ),
                            ),
                          ),
                  ),
                  if (suffix != null)
                    Transform.translate(
                      offset: const Offset(
                        16,
                        0,
                      ), // Di chuyển sang phải 16px để phun sát viền
                      child: Container(
                        width:
                            MediaQuery.of(context).size.width *
                            0.2, // Chiếm 1/5 chiều rộng màn hình
                        height: 50, // Cùng chiều cao với input
                        child: suffix,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Tạo dropdown chọn tiền tệ
  /// Hiển thị tiền tệ hiện tại (VND, USD, EUR) và cho phép chọn
  Widget _buildCurrencyDropdown() {
    return Container(
      width: double.infinity,
      height: double.infinity,
      decoration: BoxDecoration(
        color: Colors.red[400],
        borderRadius: const BorderRadius.only(
          topRight: Radius.circular(8),
          bottomRight: Radius.circular(8),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(
            _selectedCurrency,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
              fontSize: 16,
            ),
          ),
          const SizedBox(width: 4),
          const Icon(Icons.keyboard_arrow_down, color: Colors.white, size: 16),
        ],
      ),
    );
  }

  /// Tạo item giao dịch trong danh sách "Thu chi gần đây"
  /// Hiển thị: icon danh mục + tên giao dịch + ngày tháng + số tiền
  /// - transaction: dữ liệu giao dịch (IncomeExpense object)
  /// Render một group giao dịch theo ngày
  /// - Date header: "Ngày 15-04-2026"
  /// - Danh sách items trong ngày đó
  Widget _buildTransactionGroup(IncomeExpenseHistoryGroup group) {
    // Format date từ DateTime object
    final day = group.date.day.toString().padLeft(2, '0');
    final month = group.date.month.toString().padLeft(2, '0');
    final year = group.date.year;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Date header
        Padding(
          padding: const EdgeInsets.only(left: 4, top: 16, bottom: 12),
          child: Text(
            'Ngày $day-$month-$year',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: Colors.grey[600],
              fontStyle: FontStyle.italic,
            ),
          ),
        ),
        // Items
        ...group.items
            .map((transaction) => _buildTransactionItem(transaction))
            .toList(),
      ],
    );
  }

  /// Render một item giao dịch với layout mới
  /// - Icon + Category name (chữ lớn)
  /// - Note (chữ nhỏ, xám)
  /// - Số tiền (phải)
  /// Note: Không có date ở đây vì đã có date group header
  Widget _buildTransactionItem(IncomeExpense transaction) {
    final categories = ref.read(categoriesProvider);
    final Category? cat = categories.firstWhere(
      (c) => c.id == transaction.categoryId,
      orElse: () => Category(
        id: 'unknown',
        text: 'Không xác định',
        icon: '📁',
        color: '#CCCCCC',
        order: 0,
        type: transaction.type,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ),
    );

    final Color badgeColor = Color(
      int.parse('0xFF${(cat?.color ?? '#CCCCCC').substring(1)}'),
    ).withOpacity(0.2);
    final Color edgeColor = Color(
      int.parse('0xFF${(cat?.color ?? '#CCCCCC').substring(1)}'),
    );

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.grey[50],
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.grey[200]!),
      ),
      child: Row(
        children: [
          // Icon
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: badgeColor,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: edgeColor, width: 1),
            ),
            child: Center(
              child: Text(
                cat?.icon ?? '📁',
                style: const TextStyle(fontSize: 22),
              ),
            ),
          ),
          const SizedBox(width: 12),

          // Category name (lớn) + Note (nhỏ)
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Category name - chữ lớn
                Text(
                  cat?.text ?? 'Không xác định',
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 4),
                // Note - chữ nhỏ
                Text(
                  transaction.description ?? 'Không có ghi chú',
                  style: TextStyle(color: Colors.grey[600], fontSize: 12),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),

          // Số tiền
          Text(
            _formatFullCurrency(
              transaction.amount,
              transaction.currency ?? _selectedCurrency,
              transaction.type,
            ),
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 15,
              color: transaction.type == IncomeExpenseType.income
                  ? Colors.green
                  : Colors.red,
            ),
          ),
        ],
      ),
    );
  }

  /// Định dạng tiền tệ ở dạng rút gọn (M=triệu, K=nghìn)
  /// Ví dụ: 1500000 -> "1.5M", 1500 -> "1.5K"
  String _formatCurrency(double amount) {
    if (amount < 0) {
      return '${(amount.abs() / 1000000).toStringAsFixed(1)}M';
    }
    if (amount >= 1000000) {
      return '${(amount / 1000000).toStringAsFixed(1)}M';
    }
    if (amount >= 1000) {
      return '${(amount / 1000).toStringAsFixed(0)}K';
    }
    return amount.toStringAsFixed(0);
  }

  /// Định dạng tiền tệ cho tóm tắt (không thêm dấu, vì label đã rõ)
  /// Ví dụ: 1500000, "VND" -> "1.500.000₫"
  String _formatSummaryCurrency(double amount, String currency) {
    final formatter = NumberFormat.currency(
      locale: 'vi_VN',
      symbol: currency == 'VND' ? '₫' : currency,
    );
    return formatter.format(amount.abs());
  }

  /// Định dạng tiền tệ đầy đủ với ký hiệu đơn vị + dấu +/- (₫, USD, EUR, etc)
  /// Ví dụ: 1500000, "VND", income -> "+1.500.000₫"
  ///        1500000, "VND", expense -> "-1.500.000₫"
  String _formatFullCurrency(
    double amount,
    String currency,
    IncomeExpenseType type,
  ) {
    final formatter = NumberFormat.currency(
      locale: 'vi_VN',
      symbol: currency == 'VND' ? '₫' : currency,
    );
    final formatted = formatter.format(amount);
    // Thêm dấu + cho thu nhập, - cho chi tiêu
    if (type == IncomeExpenseType.income) {
      return '+$formatted';
    } else {
      return '-$formatted';
    }
  }

  /// Hiển thị date picker để người dùng chọn ngày
  /// Cập nhật _selectedDate sau khi chọn
  Future<void> _selectDate() async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked != null && picked != _selectedDate) {
      setState(() {
        _selectedDate = picked;
      });
    }
  }

  /// Thêm giao dịch (thu chỉ) vào cơ sở dữ liệu
  /// Lấy dữ liệu từ form (số tiền, ghi chú, danh mục, ngày, tiền tệ)
  /// Tạo object IncomeExpense và lưu thông qua provider
  /// Hiển thị SnackBar thông báo kết quả
  void _addTransaction() async {
    if (_selectedCategory == null) return;

    final parsedAmount =
        double.tryParse(
          _amountController.text.replaceAll(RegExp(r'[^0-9]'), '').trim(),
        ) ??
        0;

    final tx = IncomeExpense(
      id: const Uuid().v4(),
      amount: parsedAmount,
      currency: _selectedCurrency,
      date: _selectedDate,
      description: _descriptionController.text.trim(),
      type: _selectedType,
      categoryId: _selectedCategory,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      isSynced: false,
      userId: 'offline_user',
    );

    await ref.read(incomeExpensesProvider.notifier).addIncomeExpense(tx);

    // 🔄 Cập nhật lại KPI bằng cách refresh provider lịch sử
    // Điều này đảm bảo tóm tắt tài chính được cập nhật ngay lập tức
    ref.invalidate(incomeExpenseHistoryProvider);

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Đã thêm ${_selectedType == IncomeExpenseType.income ? 'thu nhập' : 'chi tiêu'} thành công!',
        ),
        backgroundColor: _selectedType == IncomeExpenseType.income
            ? Colors.green
            : Colors.red,
      ),
    );

    _descriptionController.clear();
    _amountController.text = '0';
    setState(() {
      _selectedCategory = null;
    });
  }

  /// Hiển thị dialog để thêm danh mục mới
  /// Nhập: tên danh mục, emoji icon, màu sắc (#RRGGBB)
  /// Lưu danh mục mới thông qua categoriesProvider
  void _showAddCategoryDialog() {
    final nameController = TextEditingController();
    final iconController = TextEditingController(text: '🍽️');
    final colorController = TextEditingController(text: '#FF6B6B');
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Thêm danh mục mới'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameController,
              decoration: const InputDecoration(
                labelText: 'Tên danh mục',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: iconController,
              decoration: const InputDecoration(
                labelText: 'Biểu tượng (emoji)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: colorController,
              decoration: const InputDecoration(
                labelText: 'Màu (#RRGGBB)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Hủy'),
          ),
          ElevatedButton(
            onPressed: () async {
              final text = nameController.text.trim();
              if (text.isEmpty) return;
              final id = const Uuid().v4();
              final newCategory = Category(
                id: id,
                name: text.toLowerCase(),
                text: text,
                icon: iconController.text.isEmpty ? '📁' : iconController.text,
                color: colorController.text.isEmpty
                    ? '#CCCCCC'
                    : colorController.text,
                order: 99,
                type: _selectedType,
                createdAt: DateTime.now(),
                updatedAt: DateTime.now(),
                userId: 'offline_user',
              );
              await ref
                  .read(categoriesProvider.notifier)
                  .addCategory(newCategory);
              if (mounted) Navigator.pop(context);
            },
            child: const Text('Lưu'),
          ),
        ],
      ),
    );
  }

  /// Lọc danh sách giao dịch dựa trên bộ lọc thời gian (_selectedTimeFilter)
  /// Hỗ trợ: "Hôm nay", "Tuần này", "Tháng này", "Năm này"
  /// Trả về danh sách giao dịch phù hợp với khoảng thời gian
  List<IncomeExpense> _getFilteredTransactions(
    List<IncomeExpense> allTransactions,
  ) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    switch (_selectedTimeFilter) {
      case 'Hôm nay':
        return allTransactions.where((transaction) {
          final transactionDate = DateTime(
            transaction.date.year,
            transaction.date.month,
            transaction.date.day,
          );
          return transactionDate == today;
        }).toList();

      case 'Tuần này':
        final startOfWeek = today.subtract(Duration(days: today.weekday - 1));
        final endOfWeek = startOfWeek.add(const Duration(days: 6));
        return allTransactions.where((transaction) {
          return transaction.date.isAfter(
                startOfWeek.subtract(const Duration(days: 1)),
              ) &&
              transaction.date.isBefore(endOfWeek.add(const Duration(days: 1)));
        }).toList();

      case 'Tháng này':
        return allTransactions.where((transaction) {
          return transaction.date.month == now.month &&
              transaction.date.year == now.year;
        }).toList();

      case 'Năm này':
        return allTransactions.where((transaction) {
          return transaction.date.year == now.year;
        }).toList();

      default:
        return allTransactions;
    }
  }

  void _showTimeFilterDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text('Chọn khoảng thời gian'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildTimeFilterOption('Hôm nay'),
              _buildTimeFilterOption('Tuần này'),
              _buildTimeFilterOption('Tháng này'),
              _buildTimeFilterOption('Năm này'),
            ],
          ),
        );
      },
    );
  }

  Widget _buildTimeFilterOption(String option) {
    final isSelected = _selectedTimeFilter == option;
    return ListTile(
      title: Text(
        option,
        style: TextStyle(
          color: isSelected ? Colors.pink[400] : Colors.grey[700],
          fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
        ),
      ),
      leading: isSelected
          ? Icon(Icons.check_circle, color: Colors.pink[400])
          : Icon(Icons.radio_button_unchecked, color: Colors.grey[400]),
      onTap: () {
        setState(() {
          _selectedTimeFilter = option;
        });
        Navigator.of(context).pop();
      },
    );
  }
}
