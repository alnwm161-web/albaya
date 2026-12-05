import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:image_picker/image_picker.dart';

import '../../models/product.dart';

class MarketService {
  static const _oauthRedirectUrl = 'souq-albayaa://login-callback/';
  static bool initialized = false;
  bool get isConfigured => initialized;

  SupabaseClient get _client => Supabase.instance.client;
  String? get userId => isConfigured ? _client.auth.currentUser?.id : null;
  Stream<AuthState> get authStateChanges => _client.auth.onAuthStateChange;

  Future<List<Product>> fetchProducts({int page = 0, int pageSize = 20}) async {
    final from = page * pageSize;
    final rows = await _client
        .from('products')
        .select(
          '*, categories(name_ar), profiles!products_seller_id_fkey(full_name, phone_public)',
        )
        .eq('status', 'active')
        .order('created_at', ascending: false)
        .range(from, from + pageSize - 1);
    return rows.map((row) => Product.fromMap(row)).toList();
  }

  Future<List<String>> fetchCategories() async {
    final rows = await _client
        .from('categories')
        .select('name_ar')
        .order('sort_order');
    return rows.map((row) => row['name_ar'] as String).toList(growable: false);
  }

  Stream<List<Product>> watchProducts() {
    return _client
        .from('products')
        .stream(primaryKey: ['id'])
        .eq('status', 'active')
        .map((rows) => rows.map(Product.fromMap).toList());
  }

  Future<List<Product>> fetchFavorites() async {
    final currentUserId = userId;
    if (currentUserId == null) throw StateError('يلزم تسجيل الدخول');
    final rows = await _client
        .from('favorites')
        .select(
          'products(*, categories(name_ar), profiles!products_seller_id_fkey(full_name, phone_public))',
        )
        .eq('user_id', currentUserId);
    return rows
        .map((row) => row['products'] as Map<String, dynamic>)
        .map(Product.fromMap)
        .toList();
  }

  Future<void> createSupportTicket({
    required String category,
    required String message,
  }) async {
    final currentUserId = userId;
    if (currentUserId == null) throw StateError('يلزم تسجيل الدخول');
    await _client.from('support_tickets').insert({
      'user_id': currentUserId,
      'subject': category,
      'category': category,
      'message': message,
    });
  }

  Future<List<Map<String, dynamic>>> fetchSupportTickets() async {
    final currentUserId = userId;
    if (currentUserId == null) throw StateError('يلزم تسجيل الدخول');
    final rows = await _client
        .from('support_tickets')
        .select('subject, category, message, status, admin_reply, created_at')
        .eq('user_id', currentUserId)
        .order('created_at', ascending: false);
    return rows;
  }

  Future<List<Map<String, dynamic>>> fetchAdminSupportTickets() async {
    if (userId == null) throw StateError('يلزم تسجيل الدخول');
    final rows = await _client
        .from('support_tickets')
        .select(
          'id, user_id, subject, category, message, status, admin_reply, created_at',
        )
        .order('created_at', ascending: false);
    return rows;
  }

  Future<void> updateSupportTicket({
    required String ticketId,
    required String status,
    required String reply,
  }) async {
    await _client.rpc(
      'admin_update_support_ticket',
      params: {
        'p_ticket_id': ticketId,
        'p_status': status,
        'p_admin_reply': reply,
      },
    );
  }

  Future<bool> isAppAdmin() async {
    if (userId == null) return false;
    final result = await _client.rpc('is_app_admin');
    return result == true;
  }

  Future<String?> fetchPublicSellerPhone(String sellerId) async {
    final result = await _client.rpc(
      'get_public_seller_phone',
      params: {'p_seller_id': sellerId},
    );
    return result is String ? result : null;
  }

  Future<void> deleteMyAccount() async {
    final currentUserId = userId;
    if (currentUserId == null) throw StateError('يلزم تسجيل الدخول');

    final rows = await _client
        .from('products')
        .select('images')
        .eq('seller_id', currentUserId);
    final imageUrls = <String>[];
    for (final row in rows) {
      final images = row['images'] as List<dynamic>? ?? const [];
      imageUrls.addAll(images.whereType<String>());
    }
    await deleteOwnedProductImages(imageUrls);

    await _client.rpc('delete_my_account');
    await _client.auth.signOut(scope: SignOutScope.local);
  }

  Future<List<Product>> fetchMyListings() async {
    final currentUserId = userId;
    if (currentUserId == null) throw StateError('يلزم تسجيل الدخول');
    final rows = await _client
        .from('products')
        .select(
          '*, categories(name_ar), profiles!products_seller_id_fkey(full_name, phone_public)',
        )
        .eq('seller_id', currentUserId)
        .order('created_at', ascending: false);
    return rows.map(Product.fromMap).toList();
  }

  Future<List<Product>> fetchSellerListings(String sellerId) async {
    final rows = await _client
        .from('products')
        .select(
          '*, categories(name_ar), profiles!products_seller_id_fkey(full_name, phone_public)',
        )
        .eq('seller_id', sellerId)
        .order('created_at', ascending: false);
    return rows.map(Product.fromMap).toList();
  }

  Future<List<Map<String, dynamic>>> fetchOrders({
    required bool incoming,
  }) async {
    final currentUserId = userId;
    if (currentUserId == null) throw StateError('يلزم تسجيل الدخول');
    final key = incoming ? 'seller_id' : 'buyer_id';
    final rows = await _client
        .from('orders')
        .select(
          '*, products(title, images), buyer:profiles!orders_buyer_id_fkey(full_name), seller:profiles!orders_seller_id_fkey(full_name)',
        )
        .eq(key, currentUserId)
        .order('created_at', ascending: false);
    return rows;
  }

  Stream<List<Map<String, dynamic>>> watchOrders({required bool incoming}) {
    final currentUserId = userId;
    if (currentUserId == null) throw StateError('يلزم تسجيل الدخول');
    final key = incoming ? 'seller_id' : 'buyer_id';
    return _client
        .from('orders')
        .stream(primaryKey: ['id'])
        .eq(key, currentUserId)
        .map((rows) => rows);
  }

  Future<Map<String, dynamic>> fetchProfile() async {
    final currentUserId = userId;
    if (currentUserId == null) throw StateError('يلزم تسجيل الدخول');
    final profile = await _client.rpc('get_my_profile');
    if (profile is! Map<String, dynamic>) {
      throw StateError('تعذر قراءة بيانات الملف الشخصي');
    }
    return profile;
  }

  Future<void> updateOrderStatus(
    String orderId,
    String status, {
    String? trackingReference,
    String? deliveryNotes,
  }) async {
    final update = <String, dynamic>{'status': status};
    if (trackingReference != null) {
      update['tracking_reference'] = trackingReference;
    }
    if (deliveryNotes != null) update['delivery_notes'] = deliveryNotes;
    await _client.from('orders').update(update).eq('id', orderId);
  }

  Future<void> cancelOrder(String orderId) async {
    await _client.rpc('cancel_my_order', params: {'p_order_id': orderId});
  }

  Future<Product> updateListing({
    required String productId,
    required String title,
    required String description,
    required num price,
    required String condition,
    required bool isNegotiable,
    required String governorate,
    required String district,
    required String category,
    required List<String> images,
  }) async {
    final categoryRow = await _client
        .from('categories')
        .select('id')
        .eq('name_ar', category)
        .maybeSingle();
    if (categoryRow == null) throw StateError('القسم المحدد غير موجود');
    final row = await _client
        .from('products')
        .update({
          'category_id': categoryRow['id'],
          'title': title,
          'description': description,
          'price': price,
          'condition': condition,
          'is_negotiable': isNegotiable,
          'governorate': governorate,
          'district': district,
          'images': images,
        })
        .eq('id', productId)
        .select(
          '*, categories(name_ar), profiles!products_seller_id_fkey(full_name, phone_public)',
        )
        .single();
    return Product.fromMap(row);
  }

  Future<void> setListingStatus(String productId, String status) async {
    await _client
        .from('products')
        .update({'status': status})
        .eq('id', productId);
  }

  Future<bool> deleteListing(String productId) async {
    final listing = await _client
        .from('products')
        .select('images')
        .eq('id', productId)
        .maybeSingle();
    if (listing == null) throw StateError('الإعلان غير موجود أو لا تملكه');

    await _client
        .from('products')
        .update({'status': 'hidden'})
        .eq('id', productId);
    final orders = await _client
        .from('orders')
        .select('id')
        .eq('product_id', productId)
        .limit(1);
    if (orders.isNotEmpty) return true;

    final images = (listing['images'] as List<dynamic>? ?? const [])
        .whereType<String>()
        .toList();
    await deleteOwnedProductImages(images);
    await _client.from('products').delete().eq('id', productId);
    return false;
  }

  Future<void> deleteOwnedProductImages(Iterable<String> imageUrls) async {
    final currentUserId = userId;
    if (currentUserId == null) throw StateError('يلزم تسجيل الدخول');
    final paths = <String>{};
    for (final value in imageUrls) {
      final uri = Uri.tryParse(value);
      if (uri == null) continue;
      final segments = uri.pathSegments;
      final bucketIndex = segments.indexOf('products-images');
      if (bucketIndex < 0 || bucketIndex + 1 >= segments.length) continue;
      final path = segments.skip(bucketIndex + 1).join('/');
      if (path.startsWith('$currentUserId/')) paths.add(path);
    }
    if (paths.isNotEmpty) {
      await _client.storage.from('products-images').remove(paths.toList());
    }
  }

  Future<void> updateProfile({
    required String name,
    required String phone,
    required String governorate,
    required String address,
    required bool phonePublic,
  }) async {
    final currentUserId = userId;
    if (currentUserId == null) throw StateError('يلزم تسجيل الدخول');
    await _client.rpc(
      'update_my_profile',
      params: {
        'p_full_name': name,
        'p_phone': phone,
        'p_governorate': governorate,
        'p_address': address,
        'p_phone_public': phonePublic,
      },
    );
  }

  Future<void> setFavorite(String productId, bool favorite) async {
    final currentUserId = userId;
    if (currentUserId == null) throw StateError('يلزم تسجيل الدخول');
    if (favorite) {
      await _client
          .from('favorites')
          .upsert(
            {'user_id': currentUserId, 'product_id': productId},
            onConflict: 'user_id,product_id',
            ignoreDuplicates: true,
          );
    } else {
      await _client
          .from('favorites')
          .delete()
          .eq('user_id', currentUserId)
          .eq('product_id', productId);
    }
  }

  Future<Product> createProduct(Product product) async {
    final currentUserId = userId;
    if (currentUserId == null) throw StateError('يلزم تسجيل الدخول');
    final category = await _client
        .from('categories')
        .select('id')
        .eq('name_ar', product.category)
        .maybeSingle();
    final row = await _client
        .from('products')
        .insert({
          'seller_id': currentUserId,
          'category_id': category?['id'],
          'title': product.title,
          'description': product.description,
          'price': product.price,
          'condition': product.condition,
          'status': 'active',
          'is_negotiable': product.isNegotiable,
          'governorate': product.governorate,
          'district': product.district,
          'images': product.images,
        })
        .select(
          '*, categories(name_ar), profiles!products_seller_id_fkey(full_name, phone_public)',
        )
        .single();
    return Product.fromMap(row);
  }

  Future<List<String>> uploadProductImages(List<XFile> images) async {
    final currentUserId = userId;
    if (currentUserId == null) throw StateError('يلزم تسجيل الدخول');
    final urls = <String>[];
    try {
      for (final image in images.take(6)) {
        final safeName = image.name.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
        final path =
            '$currentUserId/${DateTime.now().microsecondsSinceEpoch}_$safeName';
        await _client.storage
            .from('products-images')
            .uploadBinary(
              path,
              await image.readAsBytes(),
              fileOptions: FileOptions(
                contentType: image.mimeType ?? _imageContentType(image.name),
                upsert: false,
              ),
            );
        urls.add(_client.storage.from('products-images').getPublicUrl(path));
      }
    } catch (error) {
      try {
        await deleteOwnedProductImages(urls);
      } catch (cleanupError) {
        throw StateError(
          'تعذر رفع الصور ($error) وتنظيف الصور التي رُفعت جزئياً ($cleanupError)',
        );
      }
      rethrow;
    }
    return urls;
  }

  Future<void> createOrder(
    Product product, {
    required String governorate,
    required String address,
    required String phone,
  }) async {
    final currentUserId = userId;
    if (currentUserId == null) throw StateError('يلزم تسجيل الدخول');
    await _client.rpc(
      'create_market_order',
      params: {
        'p_product_id': product.id,
        'p_delivery_governorate': governorate,
        'p_delivery_address': address,
        'p_buyer_phone': phone,
      },
    );
  }

  String productSellerId(Product product) {
    if (!isConfigured) throw StateError('Supabase غير مهيأ');
    final sellerId = product.sellerId;
    if (sellerId == null) throw StateError('بيانات البائع غير متوفرة');
    return sellerId;
  }

  Future<void> signIn(String credential, String password) async {
    if (!isConfigured) throw StateError('أضف إعدادات Supabase أولاً');
    final isEmail = credential.contains('@');
    await _client.auth.signInWithPassword(
      email: isEmail ? credential : null,
      phone: isEmail ? null : _normalizeIraqiPhone(credential),
      password: password,
    );
  }

  Future<void> sendPhoneSignInOtp(String phone) async {
    if (!isConfigured) throw StateError('أضف إعدادات Supabase أولاً');
    await _client.auth.signInWithOtp(
      phone: _normalizeIraqiPhone(phone),
      shouldCreateUser: false,
      channel: OtpChannel.sms,
    );
  }

  Future<bool> signInWithFacebook() async {
    if (!isConfigured) throw StateError('أضف إعدادات Supabase أولاً');
    return _client.auth.signInWithOAuth(
      OAuthProvider.facebook,
      redirectTo: kIsWeb ? null : _oauthRedirectUrl,
    );
  }

  Future<bool> signUp({
    required String credential,
    required String password,
    required String name,
    required String phone,
    required String governorate,
    bool phonePublic = false,
  }) async {
    if (!isConfigured) throw StateError('أضف إعدادات Supabase أولاً');
    final isEmail = credential.contains('@');
    final response = await _client.auth.signUp(
      email: isEmail ? credential : null,
      phone: isEmail ? null : _normalizeIraqiPhone(credential),
      password: password,
      data: {
        'full_name': name,
        'phone': _normalizeIraqiPhone(phone),
        'governorate': governorate,
        'phone_public': phonePublic,
      },
    );
    return response.session != null;
  }

  Future<void> verifyPhoneOtp(String phone, String token) async {
    if (!isConfigured) throw StateError('أضف إعدادات Supabase أولاً');
    await _client.auth.verifyOTP(
      phone: _normalizeIraqiPhone(phone),
      token: token,
      type: OtpType.sms,
    );
  }

  Future<void> signOut() async {
    if (isConfigured) await _client.auth.signOut();
  }

  String _normalizeIraqiPhone(String value) {
    final phone = value.replaceAll(RegExp(r'[\s()-]'), '');
    if (phone.startsWith('+964')) return phone;
    if (phone.startsWith('964')) return '+$phone';
    if (phone.startsWith('0')) return '+964${phone.substring(1)}';
    return '+964$phone';
  }

  String _imageContentType(String name) {
    final extension = name.split('.').last.toLowerCase();
    return switch (extension) {
      'png' => 'image/png',
      'webp' => 'image/webp',
      _ => 'image/jpeg',
    };
  }
}
