import 'package:dio/dio.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import '../models/income_expense.dart';
import '../models/category.dart';
import '../models/user.dart';
import '../../core/constants/app_constants.dart';

class ApiService {
  late Dio _dio;
  String? _accessToken;

  ApiService() {
    _dio = Dio(
      BaseOptions(
        baseUrl: AppConstants.baseUrl,
        connectTimeout: const Duration(seconds: 30),
        receiveTimeout: const Duration(seconds: 30),
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
      ),
    );

    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (_accessToken != null) {
            options.headers['Authorization'] = 'Bearer $_accessToken';
          }
          handler.next(options);
        },
        onError: (error, handler) {
          if (error.response?.statusCode == 401) {
            // Token expired, handle refresh token
            _handleTokenExpired();
          }
          handler.next(error);
        },
      ),
    );
  }

  /// Lưu token truy cập vào bộ nhớ để sử dụng cho các request sau
  void setAccessToken(String token) {
    _accessToken = token;
  }

  /// Xóa token truy cập (dùng khi đăng xuất)
  void clearAccessToken() {
    _accessToken = null;
  }

  /// Xử lý khi token hết hạn - xóa token hiện tại
  Future<void> _handleTokenExpired() async {
    // Implement refresh token logic
    clearAccessToken();
  }

  /// Kiểm tra xem thiết bị có kết nối mạng không
  Future<bool> checkConnectivity() async {
    final connectivityResult = await Connectivity().checkConnectivity();
    return !connectivityResult.contains(ConnectivityResult.none);
  }

  // === Authentication APIs ===
  /// Đăng nhập người dùng với tên đăng nhập và mật khẩu, trả về user info + token
  Future<Map<String, dynamic>> login(String userName, String password) async {
    try {
      final response = await _dio.post(
        AppConstants.loginEndpoint,
        data: {'userName': userName, 'password': password},
      );

      if (response.statusCode == 200) {
        final data = response.data;

        // Common flags/structures from various backends
        final bool successFlag =
            (data is Map &&
                (data['success'] == true || data['isSuccess'] == true)) ||
            (data is Map && data['data'] != null);

        // Try to extract payload from multiple shapes
        final dynamic payload = (data is Map && data['data'] != null)
            ? data['data']
            : data;

        // Extract tokens with multiple key possibilities
        final String? accessToken = (payload is Map)
            ? (payload['accessToken'] ??
                      payload['token'] ??
                      payload['access_token'])
                  as String?
            : (data['accessToken'] ?? data['token'] ?? data['access_token'])
                  as String?;
        final String? refreshToken = (payload is Map)
            ? (payload['refreshToken'] ?? payload['refresh_token']) as String?
            : (data['refreshToken'] ?? data['refresh_token']) as String?;

        // Extract user object from multiple locations / key names
        dynamic userJson = (payload is Map)
            ? (payload['user'] ?? payload['account'] ?? payload['profile'])
            : null;
        if (userJson == null && data is Map) {
          userJson = data['user'] ?? data['account'] ?? data['profile'];
        }

        // If user not wrapped, sometimes backend returns user fields at root
        if (userJson == null && payload is Map) {
          final possibleUserKeys = ['id', 'userName', 'username', 'fullName'];
          final hasUserShape = possibleUserKeys.any(
            (k) => payload.containsKey(k),
          );
          if (hasUserShape) userJson = payload;
        }

        // Build user source map from nested user object or top-level payload
        Map<String, dynamic>? userSource;
        if (userJson is Map) {
          userSource = Map<String, dynamic>.from(userJson);
        } else if (payload is Map) {
          userSource = Map<String, dynamic>.from(payload);
        }

        if (accessToken != null) {
          final nowIso = DateTime.now().toIso8601String();
          final baseUser = userSource ?? <String, dynamic>{};
          final normalized = <String, dynamic>{
            'id':
                baseUser['id'] ??
                baseUser['userId'] ??
                baseUser['uid'] ??
                userName,
            'userName':
                baseUser['userName'] ?? baseUser['username'] ?? userName,
            'email': baseUser['email'],
            'fullName':
                baseUser['fullName'] ??
                baseUser['name'] ??
                baseUser['displayName'],
            'phone': baseUser['phone'],
            'avatar': baseUser['avatar'] ?? baseUser['avatarUrl'],
            'createdAt': baseUser['createdAt'] ?? nowIso,
            'updatedAt': baseUser['updatedAt'] ?? nowIso,
            'isOnline': true,
            'accessToken': accessToken,
            'refreshToken': refreshToken,
          };

          try {
            final user = User.fromJson(normalized);
            setAccessToken(accessToken);
            return {
              'success': true,
              'user': user,
              'accessToken': accessToken,
              'refreshToken': refreshToken,
            };
          } catch (_) {
            final user = User(
              id: normalized['id'],
              userName: normalized['userName'],
              email: normalized['email'],
              fullName: normalized['fullName'],
              phone: normalized['phone'],
              avatar: normalized['avatar'],
              createdAt: DateTime.parse(normalized['createdAt']),
              updatedAt: DateTime.parse(normalized['updatedAt']),
              isOnline: true,
              accessToken: accessToken,
              refreshToken: refreshToken,
            );
            setAccessToken(accessToken);
            return {
              'success': true,
              'user': user,
              'accessToken': accessToken,
              'refreshToken': refreshToken,
            };
          }
        }

        // Fallback: if result flagged success from backend but missing full user/token.
        if (successFlag) {
          return {
            'success': false,
            'message': data['message'] ?? 'Đăng nhập thất bại',
          };
        }
      }
      return {
        'success': false,
        'message': response.data is Map
            ? (response.data['message'] ?? 'Đăng nhập thất bại')
            : 'Đăng nhập thất bại',
      };
    } on DioException catch (e) {
      return {'success': false, 'message': _handleDioError(e)};
    } catch (e) {
      return {'success': false, 'message': 'Đã xảy ra lỗi không xác định'};
    }
  }

  /// Lấy thông tin người dùng hiện tại
  Future<Map<String, dynamic>> me() async {
    try {
      final response = await _dio.get(AppConstants.accountMeEndpoint);
      if (response.statusCode == 200) {
        final data = response.data;
        if (data['success'] == true) {
          final userData = data['data'];
          return {'success': true, 'user': User.fromJson(userData)};
        }
      }
      return {
        'success': false,
        'message':
            response.data['message'] ?? 'Lấy thông tin người dùng thất bại',
      };
    } on DioException catch (e) {
      return {'success': false, 'message': _handleDioError(e)};
    } catch (e) {
      return {'success': false, 'message': 'Đã xảy ra lỗi không xác định'};
    }
  }

  /// Đăng ký tài khoản mới với thông tin người dùng
  Future<Map<String, dynamic>> register({
    required String userName,
    required String email,
    required String password,
    required String fullName,
    String? phone,
  }) async {
    try {
      final response = await _dio.post(
        AppConstants.registerEndpoint,
        data: {
          'userName': userName,
          'email': email,
          'password': password,
          'fullName': fullName,
          'phone': phone,
        },
      );

      if (response.statusCode == 200) {
        final data = response.data;

        // Common flags/structures from various backends
        final bool successFlag =
            (data is Map &&
                (data['success'] == true || data['isSuccess'] == true)) ||
            (data is Map && data['data'] != null);

        // Try to extract payload from multiple shapes
        final dynamic payload = (data is Map && data['data'] != null)
            ? data['data']
            : data;

        // Extract token and refresh token with multiple key possibilities
        final String? token = (payload is Map)
            ? (payload['token'] ??
                      payload['accessToken'] ??
                      payload['access_token'])
                  as String?
            : (data['token'] ?? data['accessToken'] ?? data['access_token'])
                  as String?;
        final String? refreshToken = (payload is Map)
            ? (payload['refreshToken'] ?? payload['refresh_token']) as String?
            : (data['refreshToken'] ?? data['refresh_token']) as String?;

        // Extract user object from multiple locations / key names
        dynamic userJson = (payload is Map)
            ? (payload['user'] ?? payload['account'] ?? payload['profile'])
            : null;
        if (userJson == null && data is Map) {
          userJson = data['user'] ?? data['account'] ?? data['profile'];
        }

        // If user not wrapped, sometimes backend returns user fields at root
        if (userJson == null && payload is Map) {
          final possibleUserKeys = ['id', 'userName', 'username', 'fullName'];
          final hasUserShape = possibleUserKeys.any(
            (k) => payload.containsKey(k),
          );
          if (hasUserShape) userJson = payload;
        }

        if (successFlag && userJson != null) {
          // Normalize and ensure required fields for User model
          final nowIso = DateTime.now().toIso8601String();
          final userMap = Map<String, dynamic>.from(userJson as Map);
          final normalized = <String, dynamic>{
            'id':
                userJson['id'] ??
                userJson['userId'] ??
                userJson['uid'] ??
                userName,
            'userName':
                userJson['userName'] ?? userJson['username'] ?? userName,
            'email': userJson['email'],
            'fullName':
                userJson['fullName'] ??
                userJson['name'] ??
                userJson['displayName'],
            'phone': userJson['phone'],
            'avatar': userJson['avatar'] ?? userJson['avatarUrl'],
            'createdAt': userJson['createdAt'] ?? nowIso,
            'updatedAt': userJson['updatedAt'] ?? nowIso,
            'isOnline': true,
            'accessToken': token,
            'refreshToken': refreshToken,
          };

          try {
            final User user = User.fromJson(normalized);
            return {
              'success': true,
              'message': data['message'] ?? 'Đăng ký thành công',
              'user': user,
              'token': token,
            };
          } catch (_) {
            final User user = User(
              id: normalized['id'],
              userName: normalized['userName'],
              email: normalized['email'],
              fullName: normalized['fullName'],
              phone: normalized['phone'],
              avatar: normalized['avatar'],
              createdAt: DateTime.parse(normalized['createdAt']),
              updatedAt: DateTime.parse(normalized['updatedAt']),
              isOnline: true,
              accessToken: token,
              refreshToken: refreshToken,
            );
            return {
              'success': true,
              'message': data['message'] ?? 'Đăng ký thành công',
              'user': user,
              'token': token,
            };
          }
        }
      }

      return {
        'success': false,
        'message': response.data['message'] ?? 'Đăng ký thất bại',
      };
    } on DioException catch (e) {
      String message = _handleDioError(e);
      final responseData = e.response?.data;
      if (responseData != null) {
        if (responseData is Map && responseData['message'] != null) {
          message = responseData['message'].toString();
        } else if (responseData is String) {
          message = responseData;
        }
      }
      if (message.toLowerCase().contains('tồn tại')) {
        message = 'Tài khoản đã tồn tại';
      }
      return {'success': false, 'message': message};
    } catch (e) {
      return {'success': false, 'message': 'Đã xảy ra lỗi không xác định'};
    }
  }

  // === Income Expense APIs ===
  /// Lọc danh sách thu chi theo nhiều tiêu chí (loại, khoảng ngày, số tiền, ...)
  Future<Map<String, dynamic>> filterIncomeExpenses({
    int? type,
    String? search,
    String? range,
    String? currency,
    int? year,
    int? month,
    int? day,
    double? amountFrom,
    double? amountTo,
    DateTime? fromDate,
    DateTime? toDate,
    String? quickDate,
  }) async {
    try {
      final payload = <String, dynamic>{
        if (type != null) 'type': type,
        if (search != null) 'search': search,
        if (range != null) 'range': range,
        if (currency != null) 'currency': currency,
        if (year != null) 'year': year,
        if (month != null) 'month': month,
        if (day != null) 'day': day,
        if (amountFrom != null) 'amountFrom': amountFrom,
        if (amountTo != null) 'amountTo': amountTo,
        if (fromDate != null) 'fromDate': fromDate.toIso8601String(),
        if (toDate != null) 'toDate': toDate.toIso8601String(),
        if (quickDate != null) 'quickDate': quickDate,
      };

      final response = await _dio.post(
        '${AppConstants.incomeExpenseEndpoint}/filter',
        data: payload,
      );

      if (response.statusCode == 200) {
        final data = response.data;
        if (data is Map && data['success'] == true && data['data'] != null) {
          return {'success': true, 'data': data['data']};
        }
      }

      return {
        'success': false,
        'message': response.data is Map
            ? (response.data['message'] ?? 'Lấy danh sách thu chi thất bại')
            : 'Lấy danh sách thu chi thất bại',
      };
    } on DioException catch (e) {
      return {'success': false, 'message': _handleDioError(e)};
    } catch (e) {
      return {'success': false, 'message': 'Đã xảy ra lỗi không xác định'};
    }
  }

  /// Lấy lịch sử thu chi được nhóm theo ngày (day/week/month/year)
  Future<Map<String, dynamic>> getIncomeExpenseHistory({String? range}) async {
    try {
      final url = '${AppConstants.incomeExpenseEndpoint}/history';
      final fullUrl = '${AppConstants.baseUrl}$url';
      final queryParams = range != null && range.isNotEmpty
          ? {'range': range}
          : null;

      print('🔍 DEBUG: Calling getIncomeExpenseHistory');
      print('   URL: $fullUrl');
      print('   Query Params: $queryParams');
      print(
        '   Token: ${_accessToken != null ? "✅ SET (${_accessToken?.substring(0, 20)}...)" : "❌ NOT SET"}',
      );

      final response = await _dio.get(url, queryParameters: queryParams);

      print('   Status: ${response.statusCode}');
      print('   Response: ${response.data}');

      if (response.statusCode == 200) {
        final data = response.data;
        if (data is Map && data['success'] == true && data['data'] != null) {
          print(
            '   ✅ Success! Items count: ${(data['data'] as List?)?.length ?? 0}',
          );
          return {'success': true, 'data': data['data']};
        } else {
          print('   ⚠️ Response success=false or data=null');
        }
      }

      print('   ❌ Failed with status ${response.statusCode}');
      return {
        'success': false,
        'message': response.data is Map
            ? (response.data['message'] ?? 'Lấy lịch sử thu chi thất bại')
            : 'Lấy lịch sử thu chi thất bại',
      };
    } on DioException catch (e) {
      print('   ❌ DioException: ${e.message}');
      print('   Status: ${e.response?.statusCode}');
      print('   Response: ${e.response?.data}');
      return {'success': false, 'message': _handleDioError(e)};
    } catch (e) {
      print('   ❌ Exception: $e');
      return {'success': false, 'message': 'Đã xảy ra lỗi không xác định'};
    }
  }

  /// Lấy danh sách thu chi phân trang
  Future<Map<String, dynamic>> getIncomeExpenses({
    int page = 1,
    int pageSize = 20,
    String? search,
    int? type,
    String? range,
    int? year,
    int? month,
    String? currency,
  }) async {
    try {
      final queryParams = <String, dynamic>{'page': page, 'pageSize': pageSize};

      if (search != null && search.isNotEmpty) {
        queryParams['searchValue'] = search;
      }

      final response = await _dio.get(
        AppConstants.incomeExpenseEndpoint,
        queryParameters: queryParams,
      );

      if (response.statusCode == 200) {
        final data = response.data;
        if (data['success'] == true) {
          return {
            'success': true,
            'data': data['data'],
            'totalCount': data['totalCount'],
            'page': data['page'],
            'pageSize': data['pageSize'],
            'totalPages': data['totalPages'],
          };
        }
      }

      return {
        'success': false,
        'message': response.data['message'] ?? 'Lấy danh sách thất bại',
      };
    } on DioException catch (e) {
      return {'success': false, 'message': _handleDioError(e)};
    } catch (e) {
      return {'success': false, 'message': 'Đã xảy ra lỗi không xác định'};
    }
  }

  /// Tạo mới một bản ghi thu chi
  Future<Map<String, dynamic>> createIncomeExpense(
    IncomeExpense incomeExpense,
  ) async {
    try {
      final response = await _dio.post(
        AppConstants.incomeExpenseEndpoint,
        data: {
          'type': incomeExpense.type.index,
          'amount': incomeExpense.amount,
          'currency': incomeExpense.currency,
          'date': incomeExpense.date.toIso8601String(),
          'note': incomeExpense.description,
          'categoryId': incomeExpense.categoryId,
        },
      );

      if (response.statusCode == 200) {
        final data = response.data;
        if (data['success'] == true) {
          return {
            'success': true,
            'data': data['data'],
            'message': 'Tạo giao dịch thành công',
          };
        }
      }

      return {
        'success': false,
        'message': response.data['message'] ?? 'Tạo giao dịch thất bại',
      };
    } on DioException catch (e) {
      return {'success': false, 'message': _handleDioError(e)};
    } catch (e) {
      return {'success': false, 'message': 'Đã xảy ra lỗi không xác định'};
    }
  }

  /// Cập nhật một bản ghi thu chi
  Future<Map<String, dynamic>> updateIncomeExpense(
    IncomeExpense incomeExpense,
  ) async {
    try {
      final response = await _dio.put(
        '${AppConstants.incomeExpenseEndpoint}/${incomeExpense.id}',
        data: {
          'type': incomeExpense.type.index,
          'amount': incomeExpense.amount,
          'currency': incomeExpense.currency,
          'date': incomeExpense.date.toIso8601String(),
          'note': incomeExpense.description,
          'categoryId': incomeExpense.categoryId,
        },
      );

      if (response.statusCode == 200) {
        final data = response.data;
        if (data['success'] == true) {
          return {
            'success': true,
            'data': data['data'],
            'message': 'Cập nhật giao dịch thành công',
          };
        }
      }

      return {
        'success': false,
        'message': response.data['message'] ?? 'Cập nhật giao dịch thất bại',
      };
    } on DioException catch (e) {
      return {'success': false, 'message': _handleDioError(e)};
    } catch (e) {
      return {'success': false, 'message': 'Đã xảy ra lỗi không xác định'};
    }
  }

  /// Xóa một bản ghi thu chi
  Future<Map<String, dynamic>> deleteIncomeExpense(String id) async {
    try {
      final response = await _dio.delete(
        '${AppConstants.incomeExpenseEndpoint}/$id',
      );

      if (response.statusCode == 200) {
        final data = response.data;
        if (data['success'] == true) {
          return {'success': true, 'message': 'Xóa giao dịch thành công'};
        }
      }

      return {
        'success': false,
        'message': response.data['message'] ?? 'Xóa giao dịch thất bại',
      };
    } on DioException catch (e) {
      return {'success': false, 'message': _handleDioError(e)};
    } catch (e) {
      return {'success': false, 'message': 'Đã xảy ra lỗi không xác định'};
    }
  }

  // === Category APIs ===
  /// Lấy danh sách tất cả danh mục
  Future<Map<String, dynamic>> getCategories() async {
    try {
      final response = await _dio.get(AppConstants.categoryEndpoint);

      if (response.statusCode == 200) {
        final data = response.data;

        // Support both 'success' and 'responseCode' cases from backend
        final successFlag =
            (data is Map && data['success'] == true) ||
            (data is Map && data['responseCode'] == 200);

        if (successFlag && data is Map && data['data'] != null) {
          return {'success': true, 'data': data['data']};
        }

        // Fallback: maybe the API returns the list directly
        if (data is List) {
          return {'success': true, 'data': data};
        }
      }

      return {
        'success': false,
        'message': response.data is Map
            ? (response.data['message'] ?? 'Lấy danh mục thất bại')
            : 'Lấy danh mục thất bại',
      };
    } on DioException catch (e) {
      return {'success': false, 'message': _handleDioError(e)};
    } catch (e) {
      return {'success': false, 'message': 'Đã xảy ra lỗi không xác định'};
    }
  }

  /// Cập nhật một danh mục
  Future<Map<String, dynamic>> updateCategory(Category category) async {
    try {
      final response = await _dio.put(
        '${AppConstants.categoryEndpoint}/${category.id}',
        data: {
          'name': category.name,
          'text': category.text,
          'icon': category.icon,
          'color': category.color,
          'order': category.order,
          'type': category.type.index,
        },
      );
      if (response.statusCode == 200) {
        final data = response.data;
        if (data['success'] == true) {
          return {
            'success': true,
            'data': data['data'],
            'message': 'Cập nhật danh mục thành công',
          };
        }
      }
      return {
        'success': false,
        'message': response.data['message'] ?? 'Cập nhật danh mục thất bại',
      };
    } on DioException catch (e) {
      return {'success': false, 'message': _handleDioError(e)};
    } catch (e) {
      return {'success': false, 'message': 'Đã xảy ra lỗi không xác định'};
    }
  }

  /// Xóa một danh mục
  Future<Map<String, dynamic>> deleteCategory(String id) async {
    try {
      final response = await _dio.delete(
        '${AppConstants.categoryEndpoint}/$id',
      );
      if (response.statusCode == 200) {
        final data = response.data;
        if (data['success'] == true) {
          return {'success': true, 'message': 'Xóa danh mục thành công'};
        }
      }
      return {
        'success': false,
        'message': response.data['message'] ?? 'Xóa danh mục thất bại',
      };
    } on DioException catch (e) {
      return {'success': false, 'message': _handleDioError(e)};
    } catch (e) {
      return {'success': false, 'message': 'Đã xảy ra lỗi không xác định'};
    }
  }

  // === Report APIs ===
  /// Lấy báo cáo tổng quan trong khoảng thời gian
  Future<Map<String, dynamic>> getReportOverview({
    String? from,
    String? to,
  }) async {
    try {
      final response = await _dio.get(
        AppConstants.reportOverviewEndpoint,
        queryParameters: {
          if (from != null) 'from': from,
          if (to != null) 'to': to,
        },
      );
      if (response.statusCode == 200) {
        final data = response.data;
        if (data['success'] == true) {
          return {'success': true, 'data': data['data']};
        }
      }
      return {
        'success': false,
        'message': response.data['message'] ?? 'Lấy báo cáo tổng quan thất bại',
      };
    } on DioException catch (e) {
      return {'success': false, 'message': _handleDioError(e)};
    } catch (e) {
      return {'success': false, 'message': 'Đã xảy ra lỗi không xác định'};
    }
  }

  /// Lấy báo cáo thu chi theo danh mục (năm, tháng)
  Future<Map<String, dynamic>> getReportByCategory({
    required int year,
    required int month,
  }) async {
    try {
      final response = await _dio.get(
        AppConstants.reportByCategoryEndpoint,
        queryParameters: {'year': year, 'month': month},
      );
      if (response.statusCode == 200) {
        final data = response.data;
        if (data['success'] == true) {
          return {'success': true, 'data': data['data']};
        }
      }
      return {
        'success': false,
        'message':
            response.data['message'] ?? 'Lấy báo cáo theo danh mục thất bại',
      };
    } on DioException catch (e) {
      return {'success': false, 'message': _handleDioError(e)};
    } catch (e) {
      return {'success': false, 'message': 'Đã xảy ra lỗi không xác định'};
    }
  }

  /// Lấy báo cáo thu chi theo từng tháng trong năm
  Future<Map<String, dynamic>> getReportByMonth({required int year}) async {
    try {
      final response = await _dio.get(
        AppConstants.reportByMonthEndpoint,
        queryParameters: {'year': year},
      );
      if (response.statusCode == 200) {
        final data = response.data;
        if (data['success'] == true) {
          return {'success': true, 'data': data['data']};
        }
      }
      return {
        'success': false,
        'message':
            response.data['message'] ?? 'Lấy báo cáo theo tháng thất bại',
      };
    } on DioException catch (e) {
      return {'success': false, 'message': _handleDioError(e)};
    } catch (e) {
      return {'success': false, 'message': 'Đã xảy ra lỗi không xác định'};
    }
  }

  // === Settings APIs ===
  /// Lấy cài đặt của người dùng
  Future<Map<String, dynamic>> getSettings() async {
    try {
      final response = await _dio.get(AppConstants.settingsEndpoint);
      if (response.statusCode == 200) {
        final data = response.data;
        if (data['success'] == true) {
          return {'success': true, 'data': data['data']};
        }
      }
      return {
        'success': false,
        'message': response.data['message'] ?? 'Lấy cài đặt thất bại',
      };
    } on DioException catch (e) {
      return {'success': false, 'message': _handleDioError(e)};
    } catch (e) {
      return {'success': false, 'message': 'Đã xảy ra lỗi không xác định'};
    }
  }

  /// Cập nhật cài đặt của người dùng
  Future<Map<String, dynamic>> updateSettings(
    Map<String, dynamic> settings,
  ) async {
    try {
      final response = await _dio.put(
        AppConstants.settingsEndpoint,
        data: settings,
      );
      if (response.statusCode == 200) {
        final data = response.data;
        if (data['success'] == true) {
          return {
            'success': true,
            'data': data['data'],
            'message': 'Cập nhật cài đặt thành công',
          };
        }
      }
      return {
        'success': false,
        'message': response.data['message'] ?? 'Cập nhật cài đặt thất bại',
      };
    } on DioException catch (e) {
      return {'success': false, 'message': _handleDioError(e)};
    } catch (e) {
      return {'success': false, 'message': 'Đã xảy ra lỗi không xác định'};
    }
  }

  /// Tạo mới một danh mục
  Future<Map<String, dynamic>> createCategory(Category category) async {
    try {
      final response = await _dio.post(
        AppConstants.categoryEndpoint,
        data: {
          'name': category.name,
          'text': category.text,
          'icon': category.icon,
          'color': category.color,
          'order': category.order,
          'type': category.type.index,
        },
      );

      if (response.statusCode == 200) {
        final data = response.data;
        if (data['success'] == true) {
          return {
            'success': true,
            'data': data['data'],
            'message': 'Tạo danh mục thành công',
          };
        }
      }

      return {
        'success': false,
        'message': response.data['message'] ?? 'Tạo danh mục thất bại',
      };
    } on DioException catch (e) {
      return {'success': false, 'message': _handleDioError(e)};
    } catch (e) {
      return {'success': false, 'message': 'Đã xảy ra lỗi không xác định'};
    }
  }

  // === Sync APIs ===
  /// Đồng bộ dữ liệu cục bộ (thu chi, danh mục) lên server
  Future<Map<String, dynamic>> syncData({
    required List<IncomeExpense> incomeExpenses,
    required List<Category> categories,
  }) async {
    try {
      final response = await _dio.post(
        '${AppConstants.incomeExpenseEndpoint}/sync',
        data: {
          'incomeExpenses': incomeExpenses.map((e) => e.toJson()).toList(),
          'categories': categories.map((e) => e.toJson()).toList(),
        },
      );

      if (response.statusCode == 200) {
        final data = response.data;
        if (data['success'] == true) {
          return {
            'success': true,
            'message': 'Đồng bộ dữ liệu thành công',
            'syncedIds': data['data']['syncedIds'],
          };
        }
      }

      return {
        'success': false,
        'message': response.data['message'] ?? 'Đồng bộ dữ liệu thất bại',
      };
    } on DioException catch (e) {
      return {'success': false, 'message': _handleDioError(e)};
    } catch (e) {
      return {'success': false, 'message': 'Đã xảy ra lỗi không xác định'};
    }
  }

  /// Xử lý lỗi Dio và chuyển đổi thành thông báo lỗi tiếng Việt
  String _handleDioError(DioException error) {
    // If the backend sends an explicit message in the response, use it first.
    String? serverMessage;
    final responseData = error.response?.data;
    if (responseData is Map && responseData['message'] != null) {
      serverMessage = responseData['message'].toString();
    } else if (responseData is String && responseData.isNotEmpty) {
      serverMessage = responseData;
    }

    // Normalize for common Vietnamese/English messages
    final lowerMessage = serverMessage?.toLowerCase() ?? '';
    if (lowerMessage.contains('không tồn tại') ||
        lowerMessage.contains('not found') ||
        lowerMessage.contains('user not found') ||
        lowerMessage.contains('account not found')) {
      return 'Tài khoản chưa tồn tại';
    }

    if (lowerMessage.contains('mật khẩu') ||
        lowerMessage.contains('password') ||
        lowerMessage.contains('invalid password') ||
        lowerMessage.contains('wrong password')) {
      return 'Mật khẩu sai';
    }

    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return 'Kết nối bị timeout';
      case DioExceptionType.badResponse:
        switch (error.response?.statusCode) {
          case 400:
            if (serverMessage != null && serverMessage.isNotEmpty) {
              return serverMessage;
            }
            return 'Yêu cầu không hợp lệ';
          case 401:
            if (serverMessage != null && serverMessage.isNotEmpty) {
              return serverMessage;
            }
            return 'Sai tên đăng nhập hoặc mật khẩu';
          case 403:
            if (serverMessage != null && serverMessage.isNotEmpty) {
              return serverMessage;
            }
            return 'Không có quyền truy cập';
          case 404:
            if (serverMessage != null && serverMessage.isNotEmpty) {
              return serverMessage;
            }
            return 'Tài khoản chưa tồn tại';
          case 500:
            return 'Lỗi server';
          default:
            return 'Lỗi kết nối: ${error.response?.statusCode}';
        }
      case DioExceptionType.cancel:
        return 'Yêu cầu bị hủy';
      case DioExceptionType.connectionError:
        return 'Không thể kết nối đến server';
      default:
        if (serverMessage != null && serverMessage.isNotEmpty) {
          return serverMessage;
        }
        return 'Lỗi kết nối: ${error.message}';
    }
  }
}
