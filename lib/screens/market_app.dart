import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:souq_albayaa/models/product.dart';
import 'package:souq_albayaa/services/supabase/market_service.dart';

const emerald = Color(0xFF087F5B);
const ink = Color(0xFF172B26);
const muted = Color(0xFF71807B);
const surface = Color(0xFFF5F7F6);
const supportWhatsapp = String.fromEnvironment('SUPPORT_WHATSAPP');
const privacyPolicyUrl = 'https://alnwm161-web.github.io/albaya/privacy.html';
const accountDeletionUrl =
    'https://alnwm161-web.github.io/albaya/delete-account.html';
const appEnvironment = String.fromEnvironment(
  'APP_ENV',
  defaultValue: 'development',
);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const url = String.fromEnvironment('SUPABASE_URL');
  const anonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
  if ((kReleaseMode || appEnvironment == 'production') && url.isEmpty) {
    throw StateError(
      'إعدادات Supabase مطلوبة لإصدار الإنتاج. راجع تعليمات البناء في README.md.',
    );
  }
  if (url.isNotEmpty != anonKey.isNotEmpty) {
    throw StateError(
      'مرر SUPABASE_URL و SUPABASE_ANON_KEY معاً أو اتركهما فارغين للمعاينة.',
    );
  }
  if (anonKey.startsWith('sb_secret_') ||
      anonKey.startsWith('service_role') ||
      anonKey.contains('SECRET')) {
    throw StateError(
      'لا تستخدم مفتاحاً سرياً في تطبيق الويب. استخدم مفتاح publishable/anon من إعدادات Supabase.',
    );
  }
  if (url.isNotEmpty && anonKey.isNotEmpty) {
    await Supabase.initialize(url: url, publishableKey: anonKey);
    MarketService.initialized = true;
  }
  runApp(const SouqApp());
}

class SouqApp extends StatelessWidget {
  const SouqApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'سوق البياع',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      scaffoldBackgroundColor: surface,
      colorScheme: ColorScheme.fromSeed(seedColor: emerald),
      fontFamily: 'Arial',
      appBarTheme: const AppBarTheme(
        backgroundColor: surface,
        foregroundColor: ink,
        centerTitle: false,
        elevation: 0,
      ),
    ),
    home: const Directionality(
      textDirection: TextDirection.rtl,
      child: MarketShell(),
    ),
  );
}

class MarketShell extends StatefulWidget {
  const MarketShell({super.key});

  @override
  State<MarketShell> createState() => _MarketShellState();
}

class _MarketShellState extends State<MarketShell> {
  final _service = MarketService();
  final _homeScrollController = ScrollController();
  List<Product> _products = MarketService.initialized ? [] : demoProducts;
  List<Product> _favoriteProducts = [];
  final Set<String> _favorites = {};
  int _tab = 0;
  String _condition = 'الكل';
  String _governorate = 'الكل';
  String _category = 'الكل';
  String _query = '';
  bool _loading = false;
  bool _loadingMore = false;
  bool _isAdmin = false;
  int _page = 0;
  bool _hasMore = true;
  List<MarketCategory> _categories = categories;
  StreamSubscription<List<Product>>? _productSubscription;

  @override
  void initState() {
    super.initState();
    _homeScrollController.addListener(_onHomeScroll);
    _loadProducts();
    if (_service.isConfigured) {
      _productSubscription = _service.watchProducts().listen(
        (_) => _loadProducts(),
        onError: (Object error) {
          if (mounted) _showMessage('تعذر تحديث الإعلانات لحظياً: $error');
        },
      );
      _loadFavorites();
      _loadCategories();
      _loadAdminStatus();
    }
  }

  @override
  void dispose() {
    _productSubscription?.cancel();
    _homeScrollController
      ..removeListener(_onHomeScroll)
      ..dispose();
    super.dispose();
  }

  void _onHomeScroll() {
    if (_homeScrollController.position.extentAfter < 400) {
      _loadNextPage();
    }
  }

  Future<void> _loadFavorites() async {
    if (_service.userId == null) return;
    try {
      final products = await _service.fetchFavorites();
      if (mounted) {
        final previous = {
          for (final product in _favoriteProducts) product.id: product,
        };
        String? notice;
        for (final product in products) {
          final old = previous[product.id];
          if (old != null && old.price != product.price) {
            notice = 'تغيّر سعر الإعلان المحفوظ: ${product.title}';
            break;
          }
          if (old != null && old.status != 'sold' && product.status == 'sold') {
            notice = 'أصبح الإعلان المحفوظ مباعاً: ${product.title}';
            break;
          }
        }
        setState(() {
          _favoriteProducts = products;
          _favorites
            ..clear()
            ..addAll(products.map((product) => product.id));
        });
        if (notice != null) _showMessage(notice);
      }
    } catch (error) {
      if (mounted) _showMessage('تعذر تحميل المحفوظات: $error');
    }
  }

  Future<void> _loadCategories() async {
    try {
      final names = await _service.fetchCategories();
      if (!mounted || names.isEmpty) return;
      setState(() {
        _categories = names.map((name) {
          for (final category in categories) {
            if (category.name == name) return category;
          }
          return MarketCategory(name, Icons.category_rounded);
        }).toList();
      });
    } catch (error) {
      if (mounted) _showMessage('تعذر تحميل الأقسام: $error');
    }
  }

  Future<void> _loadAdminStatus() async {
    try {
      final isAdmin = await _service.isAppAdmin();
      if (mounted) setState(() => _isAdmin = isAdmin);
    } catch (error) {
      if (mounted) _showMessage('تعذر التحقق من صلاحيات الإدارة: $error');
    }
  }

  Future<void> _loadProducts() async {
    if (!_service.isConfigured) return;
    setState(() => _loading = true);
    try {
      final products = await _service.fetchProducts();
      if (mounted) {
        setState(() {
          _products = products;
          final refreshedById = {
            for (final product in products) product.id: product,
          };
          _favoriteProducts = _favoriteProducts
              .map((product) => refreshedById[product.id] ?? product)
              .toList();
          _page = 0;
          _hasMore = products.length == 20;
        });
        if (_service.userId != null) await _loadFavorites();
      }
    } catch (error) {
      if (mounted) {
        setState(() => _products = []);
        _showMessage('تعذر تحميل الإعلانات من Supabase: $error');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadNextPage() async {
    if (!_service.isConfigured || !_hasMore || _loadingMore || _loading) return;
    setState(() => _loadingMore = true);
    try {
      final nextPage = _page + 1;
      final next = await _service.fetchProducts(page: nextPage);
      if (!mounted) return;
      setState(() {
        final existing = _products.map((product) => product.id).toSet();
        _products.addAll(
          next.where((product) => !existing.contains(product.id)),
        );
        _page = nextPage;
        _hasMore = next.length == 20;
      });
    } catch (error) {
      if (mounted) _showMessage('تعذر تحميل المزيد من الإعلانات: $error');
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  List<Product> get _visibleProducts {
    return _products.where((product) {
      final matchesCondition =
          _condition == 'الكل' ||
          (_condition == 'جديد' && product.condition == 'new') ||
          (_condition == 'مستعمل' && product.condition == 'used');
      final matchesGovernorate =
          _governorate == 'الكل' || product.governorate == _governorate;
      final matchesCategory =
          _category == 'الكل' || product.category == _category;
      final search = _query.trim().toLowerCase();
      final matchesQuery =
          search.isEmpty ||
          product.title.toLowerCase().contains(search) ||
          product.governorate.toLowerCase().contains(search);
      return product.status == 'active' &&
          matchesCondition &&
          matchesGovernorate &&
          matchesCategory &&
          matchesQuery;
    }).toList();
  }

  Future<void> _toggleFavorite(Product product) async {
    final wasFavorite = _favorites.contains(product.id);
    setState(() {
      if (wasFavorite) {
        _favorites.remove(product.id);
        _favoriteProducts.removeWhere((item) => item.id == product.id);
      } else {
        _favorites.add(product.id);
        _favoriteProducts.insert(0, product);
      }
    });
    if (_service.isConfigured &&
        _service.userId != null &&
        product.sellerId != null) {
      try {
        await _service.setFavorite(product.id, !wasFavorite);
      } catch (error) {
        if (!mounted) return;
        setState(() {
          if (wasFavorite) {
            _favorites.add(product.id);
            if (!_favoriteProducts.any((item) => item.id == product.id)) {
              _favoriteProducts.add(product);
            }
          } else {
            _favorites.remove(product.id);
            _favoriteProducts.removeWhere((item) => item.id == product.id);
          }
        });
        _showMessage('تعذر تحديث المحفوظات: $error');
      }
    }
  }

  Future<void> _addListing() async {
    if (_service.isConfigured && _service.userId == null) {
      _showMessage('سجّل الدخول قبل نشر الإعلان');
      _showAuth();
      return;
    }
    final product = await Navigator.of(context).push<Product>(
      MaterialPageRoute(
        builder: (_) => AddListingScreen(categories: _categories),
      ),
    );
    if (product == null || !mounted) return;
    setState(() => _products.insert(0, product));
    _showMessage('تمت إضافة الإعلان بنجاح');
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      _homePage(),
      _categoriesPage(),
      _savedPage(),
      _profilePage(),
    ];
    return Scaffold(
      body: SafeArea(
        child: IndexedStack(index: _tab, children: pages),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _addListing,
        backgroundColor: emerald,
        foregroundColor: Colors.white,
        elevation: 3,
        shape: const CircleBorder(),
        child: const Icon(Icons.add, size: 30),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      bottomNavigationBar: BottomAppBar(
        color: Colors.white,
        height: 72,
        shape: const CircularNotchedRectangle(),
        notchMargin: 7,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            _navItem(0, Icons.home_rounded, 'الرئيسية'),
            _navItem(1, Icons.grid_view_rounded, 'الأقسام'),
            const SizedBox(width: 50),
            _navItem(2, Icons.favorite_border_rounded, 'المحفوظات'),
            _navItem(3, Icons.person_outline_rounded, 'حسابي'),
          ],
        ),
      ),
    );
  }

  Widget _navItem(int index, IconData icon, String title) {
    final selected = _tab == index;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _tab = index),
        borderRadius: BorderRadius.circular(14),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 23, color: selected ? emerald : muted),
            const SizedBox(height: 3),
            Text(
              title,
              style: TextStyle(
                fontSize: 10,
                color: selected ? emerald : muted,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _homePage() {
    final products = _visibleProducts;
    return CustomScrollView(
      controller: _homeScrollController,
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 43,
                      height: 43,
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Image.asset(
                        'assets/images/souq_albayaa_logo.webp',
                        fit: BoxFit.contain,
                      ),
                    ),
                    const SizedBox(width: 10),
                    const Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'سوق البياع',
                          style: TextStyle(
                            color: ink,
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        Text(
                          'بيع واشتري بكل سهولة',
                          style: TextStyle(color: muted, fontSize: 11),
                        ),
                      ],
                    ),
                    const Spacer(),
                  ],
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        onChanged: (value) => setState(() => _query = value),
                        decoration: InputDecoration(
                          hintText: 'ابحث عن أي شيء...',
                          hintStyle: const TextStyle(
                            color: muted,
                            fontSize: 13,
                          ),
                          prefixIcon: const Icon(Icons.search, color: emerald),
                          filled: true,
                          fillColor: Colors.white,
                          contentPadding: EdgeInsets.zero,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(15),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 9),
                    IconButton.filled(
                      style: IconButton.styleFrom(
                        backgroundColor: emerald,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: _showFilters,
                      icon: const Icon(Icons.tune_rounded, color: Colors.white),
                    ),
                  ],
                ),
                const SizedBox(height: 17),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    gradient: const LinearGradient(
                      colors: [Color(0xFF087F5B), Color(0xFF18A77A)],
                      begin: Alignment.topRight,
                      end: Alignment.bottomLeft,
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'بيع واشتري\nمن أهل منطقتك',
                              style: TextStyle(
                                color: Colors.white,
                                height: 1.35,
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 5),
                            const Text(
                              'كل ما تحتاجه.. قريب منك',
                              style: TextStyle(
                                color: Color(0xFFD8F6E9),
                                fontSize: 12,
                              ),
                            ),
                            const SizedBox(height: 13),
                            FilledButton(
                              onPressed: _addListing,
                              style: FilledButton.styleFrom(
                                backgroundColor: Colors.white,
                                foregroundColor: emerald,
                                visualDensity: VisualDensity.compact,
                              ),
                              child: const Text('أضف إعلانك'),
                            ),
                          ],
                        ),
                      ),
                      const Icon(
                        Icons.shopping_bag_rounded,
                        color: Color(0x66FFFFFF),
                        size: 82,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 19),
                _sectionHeading('تصفح حسب القسم', action: 'عرض الكل'),
                const SizedBox(height: 11),
                SizedBox(
                  height: 86,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: _categories.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 10),
                    itemBuilder: (_, index) {
                      final item = _categories[index];
                      return _CategoryChip(
                        category: item,
                        selected: _category == item.name,
                        onTap: () => setState(
                          () => _category = _category == item.name
                              ? 'الكل'
                              : item.name,
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 15),
                _sectionHeading('إعلانات قريبة منك', action: 'الأكثر حداثة'),
                const SizedBox(height: 10),
                _filterRow(),
                const SizedBox(height: 12),
                if (_loading) const LinearProgressIndicator(minHeight: 2),
              ],
            ),
          ),
        ),
        if (_loading && products.isEmpty)
          const SliverFillRemaining(
            hasScrollBody: false,
            child: Center(child: CircularProgressIndicator()),
          )
        else if (products.isEmpty)
          const SliverFillRemaining(
            hasScrollBody: false,
            child: Center(child: Text('ما لقينا إعلانات مطابقة لبحثك')),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 22),
            sliver: SliverGrid(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                childAspectRatio: .68,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
              ),
              delegate: SliverChildBuilderDelegate((context, index) {
                final product = products[index];
                return ProductCard(
                  product: product,
                  favorite: _favorites.contains(product.id),
                  onFavorite: () => _toggleFavorite(product),
                  onTap: () => _openProduct(product),
                );
              }, childCount: products.length),
            ),
          ),
        if (_loadingMore)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
            ),
          ),
      ],
    );
  }

  Widget _sectionHeading(String title, {String? action}) => Row(
    children: [
      Text(
        title,
        style: const TextStyle(
          fontSize: 16,
          color: ink,
          fontWeight: FontWeight.w800,
        ),
      ),
      const Spacer(),
      if (action != null)
        Text(action, style: const TextStyle(color: emerald, fontSize: 11)),
    ],
  );

  Widget _filterRow() => Row(
    children: [
      for (final option in ['الكل', 'جديد', 'مستعمل'])
        Padding(
          padding: const EdgeInsetsDirectional.only(end: 7),
          child: ChoiceChip(
            label: Text(option),
            selected: _condition == option,
            onSelected: (_) => setState(() => _condition = option),
            selectedColor: const Color(0xFFDDF3EA),
            labelStyle: TextStyle(
              color: _condition == option ? emerald : muted,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
            side: BorderSide.none,
            showCheckmark: false,
            padding: const EdgeInsets.symmetric(horizontal: 6),
          ),
        ),
      const Spacer(),
      Text(
        '${_visibleProducts.length} إعلان',
        style: const TextStyle(color: muted, fontSize: 11),
      ),
    ],
  );

  Widget _categoriesPage() => _simpleListPage(
    title: 'الأقسام',
    subtitle: 'اختار القسم اللي تدور عليه',
    children: _categories
        .map(
          (category) => ListTile(
            leading: CircleAvatar(
              backgroundColor: const Color(0xFFE2F2EB),
              child: Icon(category.icon, color: emerald),
            ),
            title: Text(
              category.name,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            trailing: const Icon(Icons.chevron_left, color: muted),
            onTap: () => setState(() {
              _category = category.name;
              _tab = 0;
            }),
          ),
        )
        .toList(),
  );

  Widget _savedPage() {
    final saved = _favoriteProducts;
    return _simpleListPage(
      title: 'المحفوظات',
      subtitle: 'إعلانات خليتها على بالك',
      children: saved.isEmpty
          ? const [ListTile(title: Text('ما عندك إعلانات محفوظة حالياً'))]
          : saved
                .map(
                  (product) => ListTile(
                    leading: ClipRRect(
                      borderRadius: BorderRadius.circular(9),
                      child: CachedNetworkImage(
                        imageUrl: product.image,
                        width: 55,
                        height: 55,
                        fit: BoxFit.cover,
                        placeholder: (_, _) => const ColoredBox(
                          color: Color(0xFFE9EFEC),
                          child: Center(
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                        errorWidget: (_, _, _) => const Icon(Icons.image),
                      ),
                    ),
                    title: Text(
                      product.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      '${formatPrice(product.price)} د.ع${switch (product.status) {
                        'sold' => ' • مباع',
                        'hidden' => ' • قيد الطلب',
                        _ => '',
                      }}',
                    ),
                    trailing: IconButton(
                      onPressed: () => _toggleFavorite(product),
                      icon: const Icon(Icons.favorite, color: Colors.redAccent),
                    ),
                    onTap: () => _openProduct(product),
                  ),
                )
                .toList(),
    );
  }

  Widget _profilePage() => _simpleListPage(
    title: 'حسابي',
    subtitle: _service.userId == null
        ? 'تصفح السوق كزائر'
        : 'أهلاً بك في سوق البياع',
    children: [
      Container(
        margin: const EdgeInsets.symmetric(vertical: 8),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            const CircleAvatar(
              radius: 27,
              backgroundColor: Color(0xFFE2F2EB),
              child: Icon(Icons.person, color: emerald, size: 29),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _service.userId == null ? 'زائر السوق' : 'حسابي',
                    style: const TextStyle(
                      color: ink,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 3),
                  const Text(
                    'سجّل دخولك لإدارة إعلاناتك وطلباتك',
                    style: TextStyle(color: muted, fontSize: 11),
                  ),
                ],
              ),
            ),
            if (_service.userId == null)
              TextButton(
                onPressed: _showAuth,
                child: const Text('دخول', style: TextStyle(color: emerald)),
              ),
          ],
        ),
      ),
      _profileLink(Icons.sell_outlined, 'إعلاناتي', _showMyListings),
      _profileLink(
        Icons.receipt_long_outlined,
        'طلباتي',
        () => _openOrders(false),
      ),
      _profileLink(
        Icons.local_shipping_outlined,
        'طلبات الزبائن الواردة',
        () => _openOrders(true),
      ),
      _profileLink(Icons.edit_outlined, 'تعديل بياناتي', _showProfileEdit),
      _profileLink(Icons.support_agent, 'الدعم والمساعدة', _showSupport),
      _profileLink(
        Icons.delete_outline,
        'طلب حذف الحساب عبر الويب',
        _openAccountDeletionPage,
      ),
      _profileLink(Icons.help_outline, 'الأسئلة الشائعة', _showFaq),
      _profileLink(
        Icons.description_outlined,
        'شروط الاستخدام وسياسة البيع',
        _showTerms,
      ),
      if (_service.userId != null)
        if (_isAdmin)
          _profileLink(
            Icons.admin_panel_settings_outlined,
            'إدارة تذاكر الدعم',
            _showAdminSupport,
          ),
      if (_service.userId != null)
        _profileLink(Icons.logout, 'تسجيل الخروج', () async {
          await _service.signOut();
          if (mounted) setState(() => _isAdmin = false);
        }),
      if (_service.userId != null)
        _profileLink(
          Icons.delete_forever_outlined,
          'حذف حسابي وبياناتي',
          _confirmAccountDeletion,
        ),
      _profileLink(
        Icons.privacy_tip_outlined,
        'سياسة الخصوصية',
        _showPrivacyPolicy,
      ),
    ],
  );

  Widget _profileLink(IconData icon, String title, VoidCallback onTap) =>
      ListTile(
        leading: Icon(icon, color: emerald),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        trailing: const Icon(Icons.chevron_left, color: muted),
        onTap: onTap,
      );

  Widget _simpleListPage({
    required String title,
    required String subtitle,
    required List<Widget> children,
  }) => CustomScrollView(
    slivers: [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 23, 18, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w900,
                  color: ink,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: const TextStyle(color: muted, fontSize: 12),
              ),
              const SizedBox(height: 15),
              ...children,
            ],
          ),
        ),
      ),
    ],
  );

  void _showFilters() async {
    final selected = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(18),
          children: [
            const Text(
              'اختر المحافظة',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 10),
            ...['الكل', ...governorates].map(
              (name) => ListTile(
                title: Text(name),
                trailing: name == _governorate
                    ? const Icon(Icons.check, color: emerald)
                    : null,
                onTap: () => Navigator.pop(context, name),
              ),
            ),
          ],
        ),
      ),
    );
    if (selected != null) setState(() => _governorate = selected);
  }

  void _openProduct(Product product) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ProductDetailsScreen(
          product: product,
          favorite: _favorites.contains(product.id),
          onFavorite: () => _toggleFavorite(product),
          service: _service,
          requestAuth: _showAuth,
          showMessage: _showMessage,
        ),
      ),
    );
  }

  void _showAuth() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => AuthSheet(
        service: _service,
        onSignedIn: () {
          if (mounted) setState(() {});
          _loadFavorites();
          _loadAdminStatus();
        },
      ),
    );
  }

  void _showAdminSupport() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => AdminSupportScreen(service: _service)),
    );
  }

  Future<void> _confirmAccountDeletion() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('حذف الحساب نهائياً؟'),
        content: const Text(
          'سيتم حذف بيانات ملفك وإعلاناتك وصورك، وإخفاء إعلاناتك. '
          'سيبقى سجل الطلبات بعد إزالة بياناتك الشخصية منه. لا يمكن التراجع عن ذلك.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
            child: const Text('حذف الحساب'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _service.deleteMyAccount();
      if (!mounted) return;
      setState(() {
        _isAdmin = false;
        _favoriteProducts.clear();
        _favorites.clear();
      });
      _showMessage('تم حذف الحساب وإزالة بياناتك الشخصية');
      await _loadProducts();
    } catch (error) {
      if (mounted) _showMessage('تعذر حذف الحساب: $error');
    }
  }

  void _openOrders(bool incoming) {
    if (_service.userId == null) {
      _showMessage('سجّل الدخول لمتابعة الطلبات');
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => OrdersScreen(service: _service, incoming: incoming),
      ),
    );
  }

  void _showMyListings() {
    if (_service.userId == null) {
      _showMessage('سجّل الدخول لإدارة إعلاناتك');
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            MyListingsScreen(service: _service, categories: _categories),
      ),
    );
  }

  void _showProfileEdit() {
    if (_service.userId == null) {
      _showMessage('سجّل الدخول لتعديل بياناتك');
      return;
    }
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => ProfileEditSheet(service: _service),
    );
  }

  void _showFaq() => showDialog<void>(
    context: context,
    builder: (_) => const AlertDialog(
      title: Text('الأسئلة الشائعة'),
      content: SingleChildScrollView(
        child: Text(
          'كيف أشتري؟ افتح الإعلان واضغط «اطلب الآن» أو تواصل مع البائع.\n\n'
          'كيف أنشر إعلاناً؟ سجّل الدخول ثم اضغط زر (+)، أضف التفاصيل والصور وانشر.\n\n'
          'كيف أتابع طلبي؟ من حسابي اختر «طلباتي».',
          style: TextStyle(height: 1.7),
        ),
      ),
    ),
  );

  void _showTerms() => showDialog<void>(
    context: context,
    builder: (_) => const AlertDialog(
      title: Text('شروط الاستخدام وسياسة البيع'),
      content: SingleChildScrollView(
        child: Text(
          'يلتزم البائع بوصف المنتج وحالته وسعره بدقة، وبامتلاك حق بيعه. '
          'يتفق المشتري والبائع على تفاصيل التسليم عبر بيانات الطلب أو التواصل المباشر. '
          'لا تعرض مواد مخالفة للقانون أو مضللة، وأبلغ الدعم عن أي إعلان مخالف. '
          'تُستخدم بيانات الحساب لإدارة الإعلانات والطلبات والتواصل بشأنها.',
          style: TextStyle(height: 1.7),
        ),
      ),
    ),
  );

  void _showPrivacyPolicy() => showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text('سياسة الخصوصية'),
      content: const SingleChildScrollView(
        child: Text(
          'نجمع البيانات اللازمة للحساب والإعلانات والطلبات والدعم، ولا نبيع بياناتك. '
          'رقم البائع مخفي افتراضياً ويظهر للعامة فقط إذا فعّلت إظهاره. '
          'عنوان التوصيل ورقم هاتف المشتري يقتصر الاطلاع عليهما على أطراف الطلب. '
          'يمكنك تعديل بياناتك أو حذف الحساب من «حسابي»، أو إرسال طلب حذف عبر صفحة الويب. '
          'اقرأ السياسة الكاملة لمعرفة تفاصيل الاستخدام والاحتفاظ والحذف.',
          style: TextStyle(height: 1.7),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            Navigator.of(dialogContext).pop();
            _openPrivacyPolicy();
          },
          child: const Text('قراءة السياسة كاملة'),
        ),
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('إغلاق'),
        ),
      ],
    ),
  );

  Future<void> _openPrivacyPolicy() async {
    final opened = await launchUrl(
      Uri.parse(privacyPolicyUrl),
      mode: LaunchMode.externalApplication,
    );
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذر فتح رابط سياسة الخصوصية')),
      );
    }
  }

  Future<void> _openAccountDeletionPage() async {
    final opened = await launchUrl(
      Uri.parse(accountDeletionUrl),
      mode: LaunchMode.externalApplication,
    );
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذر فتح صفحة طلب حذف الحساب')),
      );
    }
  }

  void _showSupport() => showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => SupportSheet(service: _service),
  );
}

class OrdersScreen extends StatefulWidget {
  const OrdersScreen({
    required this.service,
    required this.incoming,
    super.key,
  });
  final MarketService service;
  final bool incoming;

  @override
  State<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends State<OrdersScreen> {
  List<Map<String, dynamic>> _orders = [];
  bool _loading = true;
  String _filter = 'الكل';
  StreamSubscription<List<Map<String, dynamic>>>? _subscription;

  @override
  void initState() {
    super.initState();
    _load();
    _subscription = widget.service
        .watchOrders(incoming: widget.incoming)
        .listen(
          (updates) {
            if (!mounted) return;
            setState(() {
              for (final update in updates) {
                final index = _orders.indexWhere(
                  (order) => order['id'] == update['id'],
                );
                if (index >= 0) {
                  _orders[index] = {..._orders[index], ...update};
                } else {
                  _orders.insert(0, update);
                }
              }
            });
          },
          onError: (Object error) {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('تعذر تحديث حالة الطلب: $error')),
              );
            }
          },
        );
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final result = await widget.service.fetchOrders(
        incoming: widget.incoming,
      );
      if (mounted) setState(() => _orders = result);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('تعذر تحميل الطلبات: $error')));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final visible = _orders.where((order) {
      if (_filter == 'الكل') return true;
      if (_filter == 'قيد التجهيز') return order['status'] == 'preparing';
      if (_filter == 'قيد التوصيل') return order['status'] == 'in_transit';
      return order['status'] == 'completed' || order['status'] == 'cancelled';
    }).toList();
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.incoming ? 'الطلبات الواردة' : 'طلباتي'),
      ),
      body: Column(
        children: [
          SizedBox(
            height: 58,
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              scrollDirection: Axis.horizontal,
              children: ['الكل', 'قيد التجهيز', 'قيد التوصيل', 'السابقة']
                  .map(
                    (label) => Padding(
                      padding: const EdgeInsetsDirectional.only(end: 7),
                      child: ChoiceChip(
                        label: Text(label),
                        selected: _filter == label,
                        onSelected: (_) => setState(() => _filter = label),
                        selectedColor: const Color(0xFFDDF3EA),
                        side: BorderSide.none,
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
          if (_loading) const LinearProgressIndicator(),
          Expanded(
            child: visible.isEmpty
                ? const Center(child: Text('لا توجد طلبات في هذا القسم'))
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView.builder(
                      padding: const EdgeInsets.all(16),
                      itemCount: visible.length,
                      itemBuilder: (_, index) => _orderCard(visible[index]),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _orderCard(Map<String, dynamic> order) {
    final product = order['products'] as Map<String, dynamic>? ?? {};
    final buyer = order['buyer'] as Map<String, dynamic>? ?? {};
    final seller = order['seller'] as Map<String, dynamic>? ?? {};
    final status = order['status'] as String? ?? 'preparing';
    final orderId = order['id'] as String;
    final nextStatus = status == 'preparing'
        ? 'in_transit'
        : status == 'in_transit'
        ? 'completed'
        : null;
    final nextLabel = status == 'preparing'
        ? 'تأكيد الإرسال'
        : status == 'in_transit'
        ? 'تأكيد التسليم'
        : null;
    return Card(
      color: Colors.white,
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              product['title'] as String? ?? 'طلب سوق البياع',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 5),
            Text(
              'رقم الطلب: ${order['order_number'] ?? '—'}',
              style: const TextStyle(color: muted, fontSize: 11),
            ),
            const SizedBox(height: 5),
            Text(
              '${formatPrice(order['total_price'] as num? ?? 0)} د.ع',
              style: const TextStyle(
                color: emerald,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 5),
            Text(
              _orderStatus(status),
              style: const TextStyle(color: muted, fontSize: 12),
            ),
            const SizedBox(height: 8),
            if (widget.incoming) ...[
              Text('المشتري: ${buyer['full_name'] ?? 'مستخدم السوق'}'),
              Text('هاتف المشتري: ${order['buyer_phone'] ?? 'غير متوفر'}'),
            ] else
              Text('البائع: ${seller['full_name'] ?? 'مستخدم السوق'}'),
            Text('محافظة التوصيل: ${order['delivery_governorate'] ?? '—'}'),
            Text('عنوان التوصيل: ${order['delivery_address'] ?? '—'}'),
            if (order['tracking_reference'] != null &&
                (order['tracking_reference'] as String).isNotEmpty)
              Text('رقم التتبع / المندوب: ${order['tracking_reference']}'),
            if (order['delivery_notes'] != null &&
                (order['delivery_notes'] as String).isNotEmpty)
              Text('ملاحظات التوصيل: ${order['delivery_notes']}'),
            if (widget.incoming && nextStatus != null) ...[
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () async {
                    try {
                      final delivery = status == 'preparing'
                          ? await _requestDeliveryDetails()
                          : null;
                      if (status == 'preparing' && delivery == null) return;
                      await widget.service.updateOrderStatus(
                        orderId,
                        nextStatus,
                        trackingReference: delivery?['trackingReference'],
                        deliveryNotes: delivery?['deliveryNotes'],
                      );
                      await _load();
                    } catch (error) {
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text('تعذر تحديث حالة الطلب: $error'),
                          ),
                        );
                      }
                    }
                  },
                  style: FilledButton.styleFrom(backgroundColor: emerald),
                  child: Text(nextLabel!),
                ),
              ),
            ],
            if (status == 'preparing' &&
                (widget.incoming || order['buyer_id'] == widget.service.userId))
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton(
                  onPressed: () async {
                    final confirmed = await showDialog<bool>(
                      context: context,
                      builder: (context) => AlertDialog(
                        title: const Text('إلغاء الطلب؟'),
                        content: const Text(
                          'سيتم إلغاء الطلب وإتاحة الإعلان للشراء مجدداً.',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(context, false),
                            child: const Text('رجوع'),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.pop(context, true),
                            child: const Text('تأكيد الإلغاء'),
                          ),
                        ],
                      ),
                    );
                    if (confirmed != true) return;
                    try {
                      if (widget.incoming) {
                        await widget.service.updateOrderStatus(
                          orderId,
                          'cancelled',
                        );
                      } else {
                        await widget.service.cancelOrder(orderId);
                      }
                      await _load();
                    } catch (error) {
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('تعذر إلغاء الطلب: $error')),
                        );
                      }
                    }
                  },
                  child: const Text('إلغاء الطلب'),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<Map<String, String>?> _requestDeliveryDetails() async {
    final tracking = TextEditingController();
    final notes = TextEditingController();
    try {
      return await showDialog<Map<String, String>>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('بيانات التوصيل'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: tracking,
                decoration: const InputDecoration(
                  labelText: 'رقم التتبع أو رقم المندوب (اختياري)',
                ),
              ),
              TextField(
                controller: notes,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'ملاحظات للمشتري (اختياري)',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('رجوع'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, {
                'trackingReference': tracking.text.trim(),
                'deliveryNotes': notes.text.trim(),
              }),
              child: const Text('تأكيد الإرسال'),
            ),
          ],
        ),
      );
    } finally {
      tracking.dispose();
      notes.dispose();
    }
  }
}

String _orderStatus(String status) => switch (status) {
  'preparing' => 'قيد التجهيز',
  'in_transit' => 'قيد التوصيل',
  'completed' => 'مكتمل',
  'cancelled' => 'ملغي',
  _ => status,
};

class MyListingsScreen extends StatefulWidget {
  const MyListingsScreen({
    required this.service,
    required this.categories,
    super.key,
  });
  final MarketService service;
  final List<MarketCategory> categories;

  @override
  State<MyListingsScreen> createState() => _MyListingsScreenState();
}

class _MyListingsScreenState extends State<MyListingsScreen> {
  List<Product> _products = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final result = await widget.service.fetchMyListings();
      if (mounted) setState(() => _products = result);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('تعذر تحميل إعلاناتك: $error')));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('إعلاناتي')),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _products.isEmpty
        ? const Center(child: Text('ما عندك إعلانات منشورة حالياً'))
        : ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: _products.length,
            itemBuilder: (_, index) => _listingCard(_products[index]),
          ),
  );

  Widget _listingCard(Product product) => Card(
    color: Colors.white,
    margin: const EdgeInsets.only(bottom: 10),
    child: ListTile(
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(9),
        child: CachedNetworkImage(
          imageUrl: product.image,
          width: 54,
          height: 54,
          fit: BoxFit.cover,
          placeholder: (_, _) => const ColoredBox(
            color: Color(0xFFE9EFEC),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          ),
          errorWidget: (_, _, _) => const Icon(Icons.image),
        ),
      ),
      title: Text(product.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        '${formatPrice(product.price)} د.ع • ${switch (product.status) {
          'sold' => 'مباع',
          'hidden' => 'قيد الطلب',
          _ => 'نشط',
        }}',
      ),
      trailing: PopupMenuButton<String>(
        onSelected: (action) => _onAction(product, action),
        itemBuilder: (_) => [
          if (product.status == 'active')
            const PopupMenuItem(value: 'sold', child: Text('تحديد كمباع')),
          if (product.status == 'active')
            const PopupMenuItem(value: 'edit', child: Text('تعديل')),
          const PopupMenuItem(value: 'delete', child: Text('حذف / إخفاء')),
        ],
      ),
    ),
  );

  Future<void> _onAction(Product product, String action) async {
    try {
      if (action == 'delete') {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('حذف الإعلان؟'),
            content: Text(
              'سيتم إزالة «${product.title}» من الإعلانات النشطة. '
              'قد يُحتفظ به مخفياً إذا كان مرتبطاً بطلب سابق.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.red.shade700,
                ),
                child: const Text('حذف'),
              ),
            ],
          ),
        );
        if (confirmed != true) return;
        final archived = await widget.service.deleteListing(product.id);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                archived
                    ? 'أُخفي الإعلان للاحتفاظ بسجل الطلب'
                    : 'تم حذف الإعلان',
              ),
            ),
          );
        }
      } else if (action == 'sold') {
        await widget.service.setListingStatus(product.id, 'sold');
      } else {
        final updated = await Navigator.of(context).push<Product>(
          MaterialPageRoute(
            builder: (_) => AddListingScreen(
              categories: widget.categories,
              initialProduct: product,
            ),
          ),
        );
        if (updated == null) return;
      }
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('تعذر تحديث الإعلان: $error')));
      }
    }
  }
}

class ProfileEditSheet extends StatefulWidget {
  const ProfileEditSheet({required this.service, super.key});
  final MarketService service;

  @override
  State<ProfileEditSheet> createState() => _ProfileEditSheetState();
}

class _ProfileEditSheetState extends State<ProfileEditSheet> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _address = TextEditingController();
  String _governorate = 'بغداد';
  bool _phonePublic = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _address.dispose();
    super.dispose();
  }

  Future<void> _loadProfile() async {
    try {
      final profile = await widget.service.fetchProfile();
      if (!mounted) return;
      _name.text = profile['full_name'] as String? ?? '';
      _phone.text = profile['phone'] as String? ?? '';
      _address.text = profile['address'] as String? ?? '';
      _phonePublic = profile['phone_public'] as bool? ?? false;
      final governorate = profile['governorate'] as String?;
      setState(() {
        if (governorate != null && governorates.contains(governorate)) {
          _governorate = governorate;
        }
      });
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر تحميل بيانات الحساب: $error')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      20,
      8,
      20,
      MediaQuery.viewInsetsOf(context).bottom + 20,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'تعديل بياناتي',
          style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
        ),
        TextField(
          controller: _name,
          decoration: const InputDecoration(labelText: 'الاسم الكامل'),
        ),
        TextField(
          controller: _phone,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(labelText: 'رقم الهاتف'),
        ),
        DropdownButtonFormField<String>(
          initialValue: _governorate,
          decoration: const InputDecoration(labelText: 'المحافظة'),
          items: governorates
              .map((item) => DropdownMenuItem(value: item, child: Text(item)))
              .toList(),
          onChanged: (value) => setState(() => _governorate = value ?? 'بغداد'),
        ),
        TextField(
          controller: _address,
          decoration: const InputDecoration(labelText: 'العنوان التفصيلي'),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _phonePublic,
          onChanged: (value) => setState(() => _phonePublic = value),
          title: const Text('إظهار رقم الهاتف للزوار'),
          subtitle: const Text(
            'سيظهر رقمك مع إعلاناتك ويمكن للزوار التواصل معك مباشرة.',
          ),
        ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: _saving ? null : _save,
          style: FilledButton.styleFrom(backgroundColor: emerald),
          child: Text(_saving ? 'جارٍ الحفظ...' : 'حفظ البيانات'),
        ),
      ],
    ),
  );

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('اكتب اسمك الكامل')));
      return;
    }
    if (_phonePublic && _phone.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('أدخل رقم هاتف قبل إظهاره للزوار')),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.service.updateProfile(
        name: _name.text.trim(),
        phone: _phone.text.trim(),
        governorate: _governorate,
        address: _address.text.trim(),
        phonePublic: _phonePublic,
      );
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('تعذر حفظ البيانات: $error')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}

class ProductCard extends StatelessWidget {
  const ProductCard({
    required this.product,
    required this.favorite,
    required this.onFavorite,
    required this.onTap,
    super.key,
  });

  final Product product;
  final bool favorite;
  final VoidCallback onFavorite;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isNew = product.condition == 'new';
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(15),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  CachedNetworkImage(
                    imageUrl: product.image,
                    fit: BoxFit.cover,
                    placeholder: (_, _) => const ColoredBox(
                      color: Color(0xFFE9EFEC),
                      child: Center(
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                    errorWidget: (_, _, _) => Container(
                      color: const Color(0xFFE9EFEC),
                      child: const Icon(
                        Icons.image_not_supported_outlined,
                        color: muted,
                        size: 35,
                      ),
                    ),
                  ),
                  Positioned(
                    top: 9,
                    right: 9,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: isNew
                            ? const Color(0xFFE1F4E9)
                            : const Color(0xFFFFEBD3),
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Text(
                        isNew ? 'جديد' : 'مستعمل',
                        style: TextStyle(
                          color: isNew
                              ? const Color(0xFF16834F)
                              : const Color(0xFFB9680B),
                          fontWeight: FontWeight.w800,
                          fontSize: 10,
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 5,
                    left: 5,
                    child: Material(
                      color: Colors.white.withValues(alpha: .93),
                      shape: const CircleBorder(),
                      child: IconButton(
                        constraints: const BoxConstraints.tightFor(
                          width: 34,
                          height: 34,
                        ),
                        padding: EdgeInsets.zero,
                        onPressed: onFavorite,
                        icon: Icon(
                          favorite
                              ? Icons.favorite_rounded
                              : Icons.favorite_border_rounded,
                          size: 18,
                          color: favorite ? Colors.redAccent : ink,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 9, 10, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    product.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: ink,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    '${formatPrice(product.price)} د.ع',
                    style: const TextStyle(
                      color: emerald,
                      fontSize: 13,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  if (product.isNegotiable)
                    const Padding(
                      padding: EdgeInsets.only(top: 5),
                      child: Text(
                        'السعر قابل للتفاوض',
                        style: TextStyle(color: muted, fontSize: 11),
                      ),
                    ),
                  const SizedBox(height: 7),
                  Row(
                    children: [
                      const Icon(
                        Icons.location_on_outlined,
                        size: 13,
                        color: muted,
                      ),
                      const SizedBox(width: 3),
                      Expanded(
                        child: Text(
                          product.governorate,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: muted, fontSize: 10),
                        ),
                      ),
                      Text(
                        product.timeAgo,
                        style: const TextStyle(color: muted, fontSize: 9),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({
    required this.category,
    required this.selected,
    required this.onTap,
  });
  final MarketCategory category;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(13),
    child: Container(
      width: 74,
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 5),
      decoration: BoxDecoration(
        color: selected ? const Color(0xFFE3F4EC) : Colors.white,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: selected ? emerald : const Color(0xFFF0F2F1)),
      ),
      child: Column(
        children: [
          Icon(category.icon, color: emerald, size: 25),
          const SizedBox(height: 5),
          Text(
            category.name,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 9, color: ink),
          ),
        ],
      ),
    ),
  );
}

class ProductDetailsScreen extends StatefulWidget {
  const ProductDetailsScreen({
    required this.product,
    required this.favorite,
    required this.onFavorite,
    required this.service,
    required this.requestAuth,
    required this.showMessage,
    super.key,
  });

  final Product product;
  final bool favorite;
  final VoidCallback onFavorite;
  final MarketService service;
  final VoidCallback requestAuth;
  final ValueChanged<String> showMessage;

  @override
  State<ProductDetailsScreen> createState() => _ProductDetailsScreenState();
}

class _ProductDetailsScreenState extends State<ProductDetailsScreen> {
  late bool favorite = widget.favorite;
  late String? _sellerPhone = widget.product.sellerPhone;
  bool _loadingSellerPhone = false;

  Product get product => widget.product;
  MarketService get service => widget.service;
  VoidCallback get requestAuth => widget.requestAuth;
  ValueChanged<String> get showMessage => widget.showMessage;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text(
        'تفاصيل الإعلان',
        style: TextStyle(fontWeight: FontWeight.w800),
      ),
      actions: [
        IconButton(
          onPressed: () {
            widget.onFavorite();
            setState(() => favorite = !favorite);
          },
          icon: Icon(
            favorite ? Icons.favorite : Icons.favorite_border,
            color: favorite ? Colors.red : ink,
          ),
        ),
        IconButton(
          onPressed: _shareProduct,
          icon: const Icon(Icons.share_outlined),
        ),
      ],
    ),
    body: ListView(
      padding: const EdgeInsets.only(bottom: 100),
      children: [
        SizedBox(
          height: 290,
          child: PageView(
            children:
                (product.images.isEmpty ? [product.image] : product.images)
                    .map(
                      (image) => CachedNetworkImage(
                        imageUrl: image,
                        fit: BoxFit.cover,
                        placeholder: (_, _) => const ColoredBox(
                          color: Color(0xFFE9EFEC),
                          child: Center(
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                        errorWidget: (_, _, _) => Container(
                          color: const Color(0xFFE9EFEC),
                          child: const Icon(Icons.image, size: 60),
                        ),
                      ),
                    )
                    .toList(),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      product.title,
                      style: const TextStyle(
                        fontSize: 21,
                        color: ink,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  _ConditionBadge(condition: product.condition),
                ],
              ),
              const SizedBox(height: 9),
              Text(
                '${formatPrice(product.price)} د.ع',
                style: const TextStyle(
                  color: emerald,
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                ),
              ),
              if (product.isNegotiable)
                const Padding(
                  padding: EdgeInsets.only(top: 5),
                  child: Text(
                    'السعر قابل للتفاوض',
                    style: TextStyle(color: muted, fontSize: 11),
                  ),
                ),
              const SizedBox(height: 12),
              Row(
                children: [
                  const Icon(
                    Icons.location_on_outlined,
                    color: muted,
                    size: 18,
                  ),
                  Text(
                    '${product.governorate} - ${product.district}',
                    style: const TextStyle(color: muted, fontSize: 12),
                  ),
                  const Spacer(),
                  const Icon(Icons.access_time, size: 15, color: muted),
                  const SizedBox(width: 4),
                  Text(
                    product.timeAgo,
                    style: const TextStyle(color: muted, fontSize: 11),
                  ),
                ],
              ),
              const Divider(height: 28),
              const Text(
                'وصف المنتج',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                  color: ink,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                product.description,
                style: const TextStyle(color: Color(0xFF58635F), height: 1.7),
              ),
              const SizedBox(height: 18),
              InkWell(
                borderRadius: BorderRadius.circular(15),
                onTap: product.sellerId == null
                    ? null
                    : () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => SellerStoreScreen(
                            service: service,
                            sellerId: product.sellerId!,
                            sellerName: product.sellerName,
                          ),
                        ),
                      ),
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: Row(
                    children: [
                      const CircleAvatar(
                        backgroundColor: Color(0xFFE3F4EC),
                        child: Icon(Icons.person, color: emerald),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              product.sellerName,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const Text(
                              'تواصل مباشرة للاستفسار عن الإعلان',
                              style: TextStyle(color: muted, fontSize: 11),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
    bottomSheet: SafeArea(
      child: Container(
        color: Colors.white,
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
        child: Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: product.status != 'active'
                    ? null
                    : () {
                        if (service.userId == null) {
                          showMessage('سجّل الدخول لإرسال طلب شراء');
                          requestAuth();
                          return;
                        }
                        showModalBottomSheet<bool>(
                          context: context,
                          isScrollControlled: true,
                          showDragHandle: true,
                          builder: (_) => OrderCheckoutSheet(
                            service: service,
                            product: product,
                          ),
                        ).then((created) {
                          if (created == true) {
                            showMessage('تم إرسال طلب الشراء إلى البائع');
                          }
                        });
                      },
                icon: const Icon(Icons.shopping_bag_outlined),
                label: Text(
                  product.status == 'active' ? 'اطلب الآن' : 'غير متاح حالياً',
                ),
                style: FilledButton.styleFrom(
                  backgroundColor: emerald,
                  minimumSize: const Size(0, 48),
                ),
              ),
            ),
            const SizedBox(width: 9),
            IconButton.filledTonal(
              onPressed: () => _contactSeller(context, whatsapp: true),
              icon: const Icon(Icons.chat_outlined, color: emerald),
            ),
            IconButton.filledTonal(
              onPressed: () => _contactSeller(context, whatsapp: false),
              icon: const Icon(Icons.call_outlined, color: emerald),
            ),
          ],
        ),
      ),
    ),
  );

  Future<void> _shareProduct() async {
    final renderObject = context.findRenderObject();
    final sharePositionOrigin = renderObject is RenderBox
        ? renderObject.localToGlobal(Offset.zero) & renderObject.size
        : null;
    final text = [
      product.title,
      '${formatPrice(product.price)} د.ع',
      '${product.governorate} - ${product.district}',
      'الحالة: ${product.condition == 'new' ? 'جديد' : 'مستعمل'}',
    ].where((part) => part.trim().isNotEmpty).join('\n');
    try {
      await SharePlus.instance.share(
        ShareParams(
          text: text,
          subject: product.title,
          sharePositionOrigin: sharePositionOrigin,
        ),
      );
    } catch (error) {
      showMessage('تعذرت مشاركة الإعلان: $error');
    }
  }

  Future<void> _contactSeller(
    BuildContext context, {
    required bool whatsapp,
  }) async {
    var phone = _sellerPhone;
    if (phone == null && service.isConfigured && product.sellerId != null) {
      if (_loadingSellerPhone) return;
      setState(() => _loadingSellerPhone = true);
      try {
        phone = await service.fetchPublicSellerPhone(product.sellerId!);
        if (mounted) setState(() => _sellerPhone = phone);
      } catch (error) {
        showMessage('تعذر جلب رقم التواصل: $error');
        return;
      } finally {
        if (mounted) setState(() => _loadingSellerPhone = false);
      }
    }
    if (phone == null || phone.trim().isEmpty) {
      showMessage('رقم التواصل غير متاح أو لم يسمح البائع بإظهاره');
      return;
    }
    final digits = phone.replaceAll(RegExp(r'[^0-9+]'), '');
    final uri = whatsapp
        ? Uri.parse(
            'https://wa.me/${digits.replaceAll('+', '')}?text=${Uri.encodeComponent('السلام عليكم، أسأل عن إعلان ${product.title} بسعر ${formatPrice(product.price)} د.ع في ${product.governorate} - ${product.district}.')}',
          )
        : Uri(scheme: 'tel', path: digits);
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication) &&
        context.mounted) {
      showMessage('تعذر فتح تطبيق التواصل على هذا الجهاز');
    }
  }
}

class SellerStoreScreen extends StatefulWidget {
  const SellerStoreScreen({
    required this.service,
    required this.sellerId,
    required this.sellerName,
    super.key,
  });
  final MarketService service;
  final String sellerId;
  final String sellerName;

  @override
  State<SellerStoreScreen> createState() => _SellerStoreScreenState();
}

class _SellerStoreScreenState extends State<SellerStoreScreen> {
  List<Product> _products = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final products = await widget.service.fetchSellerListings(
        widget.sellerId,
      );
      if (mounted) setState(() => _products = products);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر تحميل متجر البائع: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final active = _products.where((item) => item.status == 'active').length;
    final sold = _products.where((item) => item.status == 'sold').length;
    return Scaffold(
      appBar: AppBar(title: const Text('متجر البائع')),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            color: Colors.white,
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                const CircleAvatar(
                  radius: 32,
                  backgroundColor: Color(0xFFE3F4EC),
                  child: Icon(Icons.person, color: emerald, size: 32),
                ),
                const SizedBox(height: 8),
                Text(
                  widget.sellerName,
                  style: const TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 18,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  '$active إعلان نشط • $sold منتج مباع',
                  style: const TextStyle(color: muted, fontSize: 12),
                ),
              ],
            ),
          ),
          if (_loading) const LinearProgressIndicator(),
          Expanded(
            child: _products.isEmpty
                ? const Center(
                    child: Text('لا توجد إعلانات لهذا البائع حالياً'),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(14),
                    itemCount: _products.length,
                    itemBuilder: (_, index) {
                      final product = _products[index];
                      return Card(
                        color: Colors.white,
                        child: ListTile(
                          leading: ClipRRect(
                            borderRadius: BorderRadius.circular(9),
                            child: CachedNetworkImage(
                              imageUrl: product.image,
                              width: 52,
                              height: 52,
                              fit: BoxFit.cover,
                              placeholder: (_, _) => const ColoredBox(
                                color: Color(0xFFE9EFEC),
                                child: Center(
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                              ),
                              errorWidget: (_, _, _) => const Icon(Icons.image),
                            ),
                          ),
                          title: Text(
                            product.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            '${formatPrice(product.price)} د.ع${product.status == 'sold' ? ' • مباع' : ''}',
                          ),
                          onTap: product.status == 'active'
                              ? () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => ProductDetailsScreen(
                                      product: product,
                                      favorite: false,
                                      onFavorite: () {},
                                      service: widget.service,
                                      requestAuth: () {},
                                      showMessage: (message) =>
                                          ScaffoldMessenger.of(context)
                                            ..hideCurrentSnackBar()
                                            ..showSnackBar(
                                              SnackBar(content: Text(message)),
                                            ),
                                    ),
                                  ),
                                )
                              : null,
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class OrderCheckoutSheet extends StatefulWidget {
  const OrderCheckoutSheet({
    required this.service,
    required this.product,
    super.key,
  });
  final MarketService service;
  final Product product;

  @override
  State<OrderCheckoutSheet> createState() => _OrderCheckoutSheetState();
}

class _OrderCheckoutSheetState extends State<OrderCheckoutSheet> {
  final _phone = TextEditingController();
  final _address = TextEditingController();
  late String _governorate = widget.product.governorate;
  bool _saving = false;

  @override
  void dispose() {
    _phone.dispose();
    _address.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      20,
      8,
      20,
      MediaQuery.viewInsetsOf(context).bottom + 20,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'تأكيد طلب الشراء',
          style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
        ),
        Text(
          '${widget.product.title} • ${formatPrice(widget.product.price)} د.ع',
          style: const TextStyle(color: muted),
        ),
        const Padding(
          padding: EdgeInsets.only(top: 6),
          child: Text(
            'هذا طلب للتنسيق مع البائع؛ الدفع والتسليم يتمان بالاتفاق المباشر.',
            textAlign: TextAlign.center,
            style: TextStyle(color: muted, fontSize: 12),
          ),
        ),
        DropdownButtonFormField<String>(
          initialValue: governorates.contains(_governorate)
              ? _governorate
              : 'بغداد',
          decoration: const InputDecoration(labelText: 'محافظة التوصيل'),
          items: governorates
              .map((item) => DropdownMenuItem(value: item, child: Text(item)))
              .toList(),
          onChanged: (value) => _governorate = value ?? 'بغداد',
        ),
        TextField(
          controller: _address,
          decoration: const InputDecoration(
            labelText: 'عنوان التوصيل بالتفصيل',
          ),
        ),
        TextField(
          controller: _phone,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(labelText: 'رقم الهاتف'),
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: _saving ? null : _submit,
            style: FilledButton.styleFrom(backgroundColor: emerald),
            child: Text(_saving ? 'جارٍ إرسال الطلب...' : 'تأكيد الطلب'),
          ),
        ),
      ],
    ),
  );

  Future<void> _submit() async {
    if (_phone.text.trim().isEmpty || _address.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('أدخل رقم الهاتف وعنوان التوصيل')),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.service.createOrder(
        widget.product,
        governorate: _governorate,
        address: _address.text.trim(),
        phone: _phone.text.trim(),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('تعذر إنشاء الطلب: $error')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}

class _ConditionBadge extends StatelessWidget {
  const _ConditionBadge({required this.condition});
  final String condition;

  @override
  Widget build(BuildContext context) {
    final isNew = condition == 'new';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: isNew ? const Color(0xFFE1F4E9) : const Color(0xFFFFEBD3),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        isNew ? 'جديد' : 'مستعمل',
        style: TextStyle(
          color: isNew ? const Color(0xFF16834F) : const Color(0xFFB9680B),
          fontSize: 11,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class AddListingScreen extends StatefulWidget {
  const AddListingScreen({
    required this.categories,
    this.initialProduct,
    super.key,
  });
  final List<MarketCategory> categories;
  final Product? initialProduct;

  @override
  State<AddListingScreen> createState() => _AddListingScreenState();
}

class _AddListingScreenState extends State<AddListingScreen> {
  final _formKey = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _description = TextEditingController();
  final _price = TextEditingController();
  final _district = TextEditingController();
  late String _category;
  late String _condition;
  late String _governorate;
  late bool _negotiable;
  bool _saving = false;
  final List<XFile> _images = [];
  final List<String> _existingImages = [];

  @override
  void initState() {
    super.initState();
    final product = widget.initialProduct;
    _category =
        widget.categories.any((category) => category.name == product?.category)
        ? product!.category
        : widget.categories.first.name;
    _condition = product?.condition ?? 'used';
    _governorate = governorates.contains(product?.governorate)
        ? product!.governorate
        : 'بغداد';
    _negotiable = product?.isNegotiable ?? false;
    if (product != null) {
      _title.text = product.title;
      _description.text = product.description;
      _price.text = product.price.toString();
      _district.text = product.district;
      _existingImages.addAll(product.images);
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _price.dispose();
    _district.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.initialProduct == null ? 'أضف إعلانك' : 'تعديل الإعلان',
      ),
    ),
    body: Form(
      key: _formKey,
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Text(
            widget.initialProduct == null
                ? 'خلّ غرضك يوصل للمشتري المناسب'
                : 'حدّث تفاصيل إعلانك وصوره',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 16),
          Container(
            height: 112,
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: const Color(0xFFDDE4E0)),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                Expanded(
                  child: _existingImages.isEmpty && _images.isEmpty
                      ? InkWell(
                          onTap: _pickImages,
                          child: const Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.add_photo_alternate_outlined,
                                color: emerald,
                              ),
                              SizedBox(height: 5),
                              Text(
                                'إضافة الصور (حتى 6)',
                                style: TextStyle(color: muted, fontSize: 12),
                              ),
                              Text(
                                'اختر صوراً واضحة للمنتج',
                                style: TextStyle(color: muted, fontSize: 10),
                              ),
                            ],
                          ),
                        )
                      : ListView(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.all(8),
                          children: [
                            for (
                              var index = 0;
                              index < _existingImages.length;
                              index++
                            )
                              _existingImagePreview(index),
                            for (var index = 0; index < _images.length; index++)
                              _pickedImagePreview(index),
                          ],
                        ),
                ),
                if (_existingImages.length + _images.length < 6)
                  IconButton(
                    onPressed: _pickImages,
                    icon: const Icon(
                      Icons.add_a_photo_outlined,
                      color: emerald,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _field(_title, 'عنوان الإعلان', required: true),
          const SizedBox(height: 12),
          _field(_description, 'وصف المنتج', maxLines: 4),
          const SizedBox(height: 12),
          _field(_district, 'المنطقة / الحي'),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _category,
            decoration: _decoration('القسم'),
            items: widget.categories
                .map(
                  (item) => DropdownMenuItem(
                    value: item.name,
                    child: Text(item.name),
                  ),
                )
                .toList(),
            onChanged: (value) => setState(
              () => _category = value ?? widget.categories.first.name,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _field(
                  _price,
                  'السعر بالدينار',
                  required: true,
                  keyboard: TextInputType.number,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _condition,
                  decoration: _decoration('حالة المنتج'),
                  items: const [
                    DropdownMenuItem(value: 'new', child: Text('جديد')),
                    DropdownMenuItem(value: 'used', child: Text('مستعمل')),
                  ],
                  onChanged: (value) =>
                      setState(() => _condition = value ?? 'used'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _governorate,
            decoration: _decoration('المحافظة'),
            items: governorates
                .map((name) => DropdownMenuItem(value: name, child: Text(name)))
                .toList(),
            onChanged: (value) =>
                setState(() => _governorate = value ?? 'بغداد'),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('السعر قابل للتفاوض'),
            value: _negotiable,
            activeThumbColor: emerald,
            onChanged: (value) => setState(() => _negotiable = value),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _saving ? null : _submit,
            style: FilledButton.styleFrom(
              backgroundColor: emerald,
              minimumSize: const Size(0, 50),
            ),
            child: Text(
              _saving
                  ? 'جارٍ الحفظ...'
                  : widget.initialProduct == null
                  ? 'انشر الإعلان'
                  : 'حفظ التعديلات',
            ),
          ),
        ],
      ),
    ),
  );

  InputDecoration _decoration(String label) => InputDecoration(
    labelText: label,
    filled: true,
    fillColor: Colors.white,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: Color(0xFFE4EAE7)),
    ),
  );

  Widget _field(
    TextEditingController controller,
    String label, {
    bool required = false,
    int maxLines = 1,
    TextInputType keyboard = TextInputType.text,
  }) => TextFormField(
    controller: controller,
    maxLines: maxLines,
    keyboardType: keyboard,
    validator: required
        ? (value) =>
              value == null || value.trim().isEmpty ? 'هذا الحقل مطلوب' : null
        : null,
    decoration: _decoration(label),
  );

  Widget _existingImagePreview(int index) => Padding(
    padding: const EdgeInsetsDirectional.only(end: 7),
    child: Stack(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(9),
          child: CachedNetworkImage(
            imageUrl: _existingImages[index],
            width: 82,
            height: 92,
            fit: BoxFit.cover,
            placeholder: (_, _) => const ColoredBox(
              color: Color(0xFFE9EFEC),
              child: SizedBox(
                width: 82,
                height: 92,
                child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
              ),
            ),
            errorWidget: (_, _, _) => const SizedBox(
              width: 82,
              height: 92,
              child: Icon(Icons.image_not_supported_outlined),
            ),
          ),
        ),
        Positioned(
          top: 0,
          left: 0,
          child: IconButton(
            onPressed: () => setState(() => _existingImages.removeAt(index)),
            icon: const Icon(Icons.cancel, color: Colors.red),
          ),
        ),
      ],
    ),
  );

  Widget _pickedImagePreview(int index) => Padding(
    padding: const EdgeInsetsDirectional.only(end: 7),
    child: Stack(
      children: [
        FutureBuilder<Uint8List>(
          future: _images[index].readAsBytes(),
          builder: (context, snapshot) => snapshot.hasData
              ? ClipRRect(
                  borderRadius: BorderRadius.circular(9),
                  child: Image.memory(
                    snapshot.data!,
                    width: 82,
                    height: 92,
                    fit: BoxFit.cover,
                  ),
                )
              : const SizedBox(
                  width: 82,
                  height: 92,
                  child: Center(
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
        ),
        Positioned(
          top: 0,
          left: 0,
          child: IconButton(
            onPressed: () => setState(() => _images.removeAt(index)),
            icon: const Icon(Icons.cancel, color: Colors.red),
          ),
        ),
      ],
    ),
  );

  Future<void> _pickImages() async {
    final selected = await ImagePicker().pickMultiImage(imageQuality: 82);
    if (!mounted || selected.isEmpty) return;
    final remaining = 6 - _existingImages.length - _images.length;
    setState(() {
      _images.addAll(selected.take(remaining));
    });
    if (selected.length > remaining) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('يمكنك اختيار 6 صور كحد أقصى')),
      );
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final numericPrice = num.tryParse(_price.text.replaceAll(',', ''));
    if (numericPrice == null || numericPrice <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('أدخل سعراً صحيحاً بالدينار')),
      );
      return;
    }
    setState(() => _saving = true);
    final service = MarketService();
    final uploadedImages = <String>[];
    try {
      if (service.isConfigured && service.userId == null) {
        throw StateError('سجّل الدخول قبل نشر الإعلان');
      }
      if (service.isConfigured) {
        uploadedImages.addAll(await service.uploadProductImages(_images));
      }
      final original = widget.initialProduct;
      final imageUrls = [..._existingImages, ...uploadedImages];
      final firstImage = imageUrls.isNotEmpty
          ? imageUrls.first
          : original?.image ?? '';
      final draft = Product(
        id: original?.id ?? DateTime.now().microsecondsSinceEpoch.toString(),
        title: _title.text.trim(),
        description: _description.text.trim(),
        price: numericPrice,
        condition: _condition,
        status: original?.status ?? 'active',
        isNegotiable: _negotiable,
        governorate: _governorate,
        district: _district.text.trim(),
        category: _category,
        sellerName: original?.sellerName ?? 'زائر السوق',
        sellerId: original?.sellerId,
        sellerPhone: original?.sellerPhone,
        image: firstImage,
        images: imageUrls,
        timeAgo: original?.timeAgo ?? 'الآن',
      );
      if (service.isConfigured) {
        if (original == null) {
          final saved = await service.createProduct(draft);
          if (mounted) Navigator.pop(context, saved);
        } else {
          final saved = await service.updateListing(
            productId: original.id,
            title: draft.title,
            description: draft.description,
            price: draft.price,
            condition: draft.condition,
            isNegotiable: draft.isNegotiable,
            governorate: draft.governorate,
            district: draft.district,
            category: draft.category,
            images: imageUrls,
          );
          final removedImages = original.images
              .where((image) => !imageUrls.contains(image))
              .toList();
          if (removedImages.isNotEmpty) {
            try {
              await service.deleteOwnedProductImages(removedImages);
            } catch (error) {
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      'تم حفظ التعديل، لكن تعذر حذف بعض الصور القديمة: $error',
                    ),
                  ),
                );
              }
            }
          }
          if (mounted) Navigator.pop(context, saved);
        }
      } else {
        if (mounted) Navigator.pop(context, draft);
      }
    } catch (error) {
      if (service.isConfigured && uploadedImages.isNotEmpty) {
        try {
          await service.deleteOwnedProductImages(uploadedImages);
        } catch (cleanupError) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  'تعذر تنظيف الصور المرفوعة بعد فشل الحفظ: $cleanupError',
                ),
              ),
            );
          }
        }
      }
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('تعذر نشر الإعلان: $error')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}

enum _AuthMethod { email, phone }

class AuthSheet extends StatefulWidget {
  const AuthSheet({required this.service, required this.onSignedIn, super.key});
  final MarketService service;
  final VoidCallback onSignedIn;

  @override
  State<AuthSheet> createState() => _AuthSheetState();
}

class _AuthSheetState extends State<AuthSheet> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirmPassword = TextEditingController();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _otp = TextEditingController();
  String _governorate = 'بغداد';
  _AuthMethod _authMethod = _AuthMethod.email;
  bool _registering = false;
  bool _phonePublic = false;
  bool _awaitingPhoneOtp = false;
  bool _emailConfirmationSent = false;
  bool _passwordVisible = false;
  String? _phoneForOtp;
  bool _busy = false;
  bool _sendingPhoneOtp = false;
  bool _facebookSignInPending = false;
  StreamSubscription<AuthState>? _authSubscription;

  @override
  void initState() {
    super.initState();
    _authSubscription = widget.service.authStateChanges.listen((state) {
      if (!_facebookSignInPending || state.event != AuthChangeEvent.signedIn) {
        return;
      }
      _facebookSignInPending = false;
      widget.onSignedIn();
      if (mounted) Navigator.of(context).pop();
    });
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    _email.dispose();
    _password.dispose();
    _confirmPassword.dispose();
    _name.dispose();
    _phone.dispose();
    _otp.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 12, 20, bottomInset + 20),
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 520,
              maxHeight: MediaQuery.sizeOf(context).height * .9,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: emerald.withValues(alpha: .1),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: const Icon(
                          Icons.storefront_outlined,
                          color: emerald,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _emailConfirmationSent
                                  ? 'تحقق من بريدك'
                                  : _awaitingPhoneOtp
                                  ? 'تأكيد رقم الهاتف'
                                  : _registering
                                  ? 'إنشاء حساب جديد'
                                  : 'مرحباً بعودتك',
                              style: const TextStyle(
                                color: ink,
                                fontSize: 20,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              _emailConfirmationSent
                                  ? 'خطوة أخيرة لتفعيل حسابك'
                                  : _awaitingPhoneOtp
                                  ? 'أدخل الرمز المرسل برسالة SMS'
                                  : _registering
                                  ? 'انضم إلى سوق البياع'
                                  : 'سجّل الدخول لمتابعة حسابك',
                              style: const TextStyle(
                                color: muted,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'إغلاق',
                        onPressed: _busy
                            ? null
                            : () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  const SizedBox(height: 22),
                  if (_emailConfirmationSent)
                    _buildEmailConfirmation()
                  else ...[
                    if (!_awaitingPhoneOtp) ...[
                      SegmentedButton<bool>(
                        segments: const [
                          ButtonSegment(
                            value: false,
                            icon: Icon(Icons.login),
                            label: Text('تسجيل الدخول'),
                          ),
                          ButtonSegment(
                            value: true,
                            icon: Icon(Icons.person_add_alt_1),
                            label: Text('حساب جديد'),
                          ),
                        ],
                        selected: {_registering},
                        onSelectionChanged: _busy
                            ? null
                            : (selection) => setState(() {
                                _registering = selection.first;
                                _formKey.currentState?.reset();
                              }),
                      ),
                      const SizedBox(height: 16),
                      SegmentedButton<_AuthMethod>(
                        segments: const [
                          ButtonSegment(
                            value: _AuthMethod.email,
                            icon: Icon(Icons.email_outlined),
                            label: Text('البريد الإلكتروني'),
                          ),
                          ButtonSegment(
                            value: _AuthMethod.phone,
                            icon: Icon(Icons.sms_outlined),
                            label: Text('الهاتف'),
                          ),
                        ],
                        selected: {_authMethod},
                        onSelectionChanged: _busy
                            ? null
                            : (selection) => setState(() {
                                _authMethod = selection.first;
                                _formKey.currentState?.reset();
                              }),
                      ),
                    ],
                    const SizedBox(height: 16),
                    Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_awaitingPhoneOtp) ...[
                            Text(
                              'أرسلنا رمز التحقق إلى $_phoneForOtp',
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: muted, height: 1.6),
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              controller: _otp,
                              keyboardType: TextInputType.number,
                              textAlign: TextAlign.center,
                              textDirection: TextDirection.ltr,
                              autofillHints: const [AutofillHints.oneTimeCode],
                              decoration: const InputDecoration(
                                labelText: 'رمز SMS',
                                prefixIcon: Icon(Icons.verified_user_outlined),
                                hintText: 'أدخل رمز التحقق',
                              ),
                              validator: (value) =>
                                  value == null || value.trim().isEmpty
                                  ? 'أدخل رمز التحقق'
                                  : null,
                            ),
                          ] else ...[
                            if (_registering) ...[
                              TextFormField(
                                controller: _name,
                                textCapitalization: TextCapitalization.words,
                                textInputAction: TextInputAction.next,
                                autofillHints: const [AutofillHints.name],
                                decoration: const InputDecoration(
                                  labelText: 'الاسم الكامل',
                                  prefixIcon: Icon(Icons.person_outline),
                                ),
                                validator: (value) =>
                                    _registering &&
                                        (value == null || value.trim().isEmpty)
                                    ? 'أدخل الاسم الكامل'
                                    : null,
                              ),
                              const SizedBox(height: 12),
                            ],
                            if (_authMethod == _AuthMethod.email) ...[
                              TextFormField(
                                controller: _email,
                                keyboardType: TextInputType.emailAddress,
                                textDirection: TextDirection.ltr,
                                textInputAction: TextInputAction.next,
                                autofillHints: const [AutofillHints.email],
                                decoration: const InputDecoration(
                                  labelText: 'البريد الإلكتروني',
                                  prefixIcon: Icon(Icons.alternate_email),
                                ),
                                validator: (value) {
                                  final email = value?.trim() ?? '';
                                  if (email.isEmpty) {
                                    return 'أدخل بريدك الإلكتروني';
                                  }
                                  if (!email.contains('@') ||
                                      !email.split('@').last.contains('.')) {
                                    return 'تحقق من صيغة البريد الإلكتروني';
                                  }
                                  return null;
                                },
                              ),
                              if (_registering) ...[
                                const SizedBox(height: 12),
                                TextFormField(
                                  controller: _phone,
                                  keyboardType: TextInputType.phone,
                                  textDirection: TextDirection.ltr,
                                  textInputAction: TextInputAction.next,
                                  autofillHints: const [
                                    AutofillHints.telephoneNumber,
                                  ],
                                  decoration: const InputDecoration(
                                    labelText: 'رقم واتساب',
                                    hintText: '07xxxxxxxxx أو +9647xxxxxxxxx',
                                    prefixIcon: Icon(Icons.phone_iphone),
                                  ),
                                  validator: (value) =>
                                      value == null || value.trim().isEmpty
                                      ? 'أدخل رقم واتساب للتواصل'
                                      : null,
                                ),
                                const Padding(
                                  padding: EdgeInsets.only(top: 6),
                                  child: Text(
                                    'البريد لتسجيل الدخول، ورقم واتساب للتواصل فقط.',
                                    style: TextStyle(
                                      color: muted,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                              ],
                            ] else ...[
                              TextFormField(
                                controller: _phone,
                                keyboardType: TextInputType.phone,
                                textDirection: TextDirection.ltr,
                                textInputAction: TextInputAction.next,
                                autofillHints: const [
                                  AutofillHints.telephoneNumber,
                                ],
                                decoration: InputDecoration(
                                  labelText: _registering
                                      ? 'رقم الهاتف / واتساب'
                                      : 'رقم الهاتف',
                                  hintText: '07xxxxxxxxx أو +9647xxxxxxxxx',
                                  prefixIcon: const Icon(Icons.phone_iphone),
                                ),
                                validator: (value) =>
                                    value == null || value.trim().isEmpty
                                    ? 'أدخل رقم الهاتف'
                                    : null,
                              ),
                              if (_registering)
                                const Padding(
                                  padding: EdgeInsets.only(top: 6),
                                  child: Text(
                                    'سيُرسل رمز SMS لهذا الرقم، وسيُستخدم أيضاً للتواصل عبر واتساب.',
                                    style: TextStyle(
                                      color: muted,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                            ],
                            const SizedBox(height: 12),
                            if (_registering ||
                                _authMethod == _AuthMethod.email) ...[
                              TextFormField(
                                controller: _password,
                                obscureText: !_passwordVisible,
                                textDirection: TextDirection.ltr,
                                textInputAction: _registering
                                    ? TextInputAction.next
                                    : TextInputAction.done,
                                autofillHints: [
                                  _registering
                                      ? AutofillHints.newPassword
                                      : AutofillHints.password,
                                ],
                                decoration: InputDecoration(
                                  labelText: 'كلمة المرور',
                                  prefixIcon: const Icon(Icons.lock_outline),
                                  suffixIcon: IconButton(
                                    tooltip: _passwordVisible
                                        ? 'إخفاء كلمة المرور'
                                        : 'إظهار كلمة المرور',
                                    onPressed: () => setState(
                                      () =>
                                          _passwordVisible = !_passwordVisible,
                                    ),
                                    icon: Icon(
                                      _passwordVisible
                                          ? Icons.visibility_off_outlined
                                          : Icons.visibility_outlined,
                                    ),
                                  ),
                                ),
                                validator: (value) {
                                  final password = value ?? '';
                                  if (password.isEmpty) {
                                    return 'أدخل كلمة المرور';
                                  }
                                  if (_registering && password.length < 6) {
                                    return 'يجب ألا تقل كلمة المرور عن 6 أحرف';
                                  }
                                  return null;
                                },
                              ),
                            ],
                            if (_registering) ...[
                              const SizedBox(height: 12),
                              TextFormField(
                                controller: _confirmPassword,
                                obscureText: !_passwordVisible,
                                textDirection: TextDirection.ltr,
                                textInputAction: TextInputAction.done,
                                decoration: const InputDecoration(
                                  labelText: 'تأكيد كلمة المرور',
                                  prefixIcon: Icon(Icons.lock_reset_outlined),
                                ),
                                validator: (value) => value != _password.text
                                    ? 'كلمتا المرور غير متطابقتين'
                                    : null,
                              ),
                            ],
                            if (_registering) ...[
                              const SizedBox(height: 12),
                              DropdownButtonFormField<String>(
                                initialValue: _governorate,
                                decoration: const InputDecoration(
                                  labelText: 'المحافظة',
                                  prefixIcon: Icon(Icons.location_on_outlined),
                                ),
                                items: governorates
                                    .map(
                                      (name) => DropdownMenuItem(
                                        value: name,
                                        child: Text(name),
                                      ),
                                    )
                                    .toList(),
                                onChanged: (value) => setState(
                                  () => _governorate = value ?? 'بغداد',
                                ),
                              ),
                              const SizedBox(height: 4),
                              SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                value: _phonePublic,
                                onChanged: (value) =>
                                    setState(() => _phonePublic = value),
                                title: const Text('إظهار رقم واتساب للزوار'),
                                subtitle: const Text(
                                  'اختياري؛ يبقى الرقم مخفياً ما لم تفعّل هذا الخيار.',
                                ),
                              ),
                            ],
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _busy ? null : _signIn,
                        style: FilledButton.styleFrom(
                          backgroundColor: emerald,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                        icon: _busy
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : Icon(
                                _awaitingPhoneOtp
                                    ? Icons.verified_outlined
                                    : _registering
                                    ? Icons.person_add_alt_1
                                    : Icons.login,
                              ),
                        label: Text(
                          _busy
                              ? _sendingPhoneOtp
                                    ? 'جارٍ إرسال الرمز...'
                                    : 'جارٍ التحقق...'
                              : _awaitingPhoneOtp
                              ? 'تأكيد الرمز'
                              : _registering
                              ? 'إنشاء الحساب'
                              : _authMethod == _AuthMethod.phone
                              ? 'إرسال رمز SMS'
                              : 'تسجيل الدخول',
                        ),
                      ),
                    ),
                    if (!_registering && !_awaitingPhoneOtp) ...[
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _signInWithFacebook,
                        icon: const Icon(
                          Icons.facebook,
                          color: Color(0xFF1877F2),
                        ),
                        label: const Text('المتابعة باستخدام Facebook'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: ink,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEmailConfirmation() => Column(
    children: [
      Container(
        width: 72,
        height: 72,
        decoration: BoxDecoration(
          color: emerald.withValues(alpha: .1),
          borderRadius: BorderRadius.circular(24),
        ),
        child: const Icon(
          Icons.mark_email_read_outlined,
          color: emerald,
          size: 36,
        ),
      ),
      const SizedBox(height: 16),
      const Text(
        'تحقق من بريدك الإلكتروني',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 8),
      Text(
        'أرسلنا تعليمات تفعيل الحساب إلى ${_email.text.trim()}. '
        'بعد تأكيد البريد، ارجع إلى التطبيق وسجّل الدخول.',
        textAlign: TextAlign.center,
        style: const TextStyle(color: muted, height: 1.7),
      ),
      const SizedBox(height: 20),
      SizedBox(
        width: double.infinity,
        child: FilledButton(
          onPressed: () => setState(() {
            _emailConfirmationSent = false;
            _registering = false;
            _password.clear();
            _confirmPassword.clear();
          }),
          child: const Text('العودة إلى تسجيل الدخول'),
        ),
      ),
    ],
  );

  Future<void> _signIn() async {
    if (_emailConfirmationSent) return;
    if (!_formKey.currentState!.validate()) return;
    _facebookSignInPending = false;
    setState(() {
      _busy = true;
      _sendingPhoneOtp =
          !_awaitingPhoneOtp &&
          !_registering &&
          _authMethod == _AuthMethod.phone;
    });
    try {
      if (_awaitingPhoneOtp) {
        await widget.service.verifyPhoneOtp(_phoneForOtp!, _otp.text.trim());
        widget.onSignedIn();
        if (mounted) Navigator.pop(context);
      } else if (!_registering && _authMethod == _AuthMethod.phone) {
        final phone = _phone.text.trim();
        await widget.service.sendPhoneSignInOtp(phone);
        if (!mounted) return;
        setState(() {
          _awaitingPhoneOtp = true;
          _phoneForOtp = phone;
          _otp.clear();
        });
        _showAuthMessage('تم إرسال رمز التحقق عبر SMS إلى $phone');
      } else if (_registering) {
        final isEmail = _authMethod == _AuthMethod.email;
        final credential = isEmail ? _email.text.trim() : _phone.text.trim();
        final hasSession = await widget.service.signUp(
          credential: credential,
          password: _password.text,
          name: _name.text.trim(),
          phone: _phone.text.trim(),
          governorate: _governorate,
          phonePublic: _phonePublic,
        );
        if (!mounted) return;
        if (!isEmail && !hasSession) {
          setState(() {
            _awaitingPhoneOtp = true;
            _phoneForOtp = credential;
            _password.clear();
            _confirmPassword.clear();
          });
        } else if (isEmail && !hasSession) {
          setState(() {
            _emailConfirmationSent = true;
            _password.clear();
            _confirmPassword.clear();
          });
        } else {
          if (hasSession) widget.onSignedIn();
          _showAuthMessage('تم إنشاء الحساب بنجاح.');
          Navigator.pop(context);
        }
      } else {
        final credential = _authMethod == _AuthMethod.email
            ? _email.text.trim()
            : _phone.text.trim();
        await widget.service.signIn(credential, _password.text);
        widget.onSignedIn();
        if (mounted) Navigator.pop(context);
      }
    } catch (error) {
      if (mounted) _showAuthMessage('تعذر إكمال العملية: $error');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _sendingPhoneOtp = false;
        });
      }
    }
  }

  Future<void> _signInWithFacebook() async {
    setState(() {
      _busy = true;
      _facebookSignInPending = true;
    });
    try {
      final launched = await widget.service.signInWithFacebook();
      if (!launched && mounted) {
        _facebookSignInPending = false;
        _showAuthMessage('تعذر فتح تسجيل الدخول عبر Facebook.');
      }
    } catch (error) {
      _facebookSignInPending = false;
      if (mounted) _showAuthMessage('تعذر تسجيل الدخول عبر Facebook: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showAuthMessage(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }
}

class SupportSheet extends StatefulWidget {
  const SupportSheet({required this.service, super.key});
  final MarketService service;

  @override
  State<SupportSheet> createState() => _SupportSheetState();
}

class _SupportSheetState extends State<SupportSheet> {
  final _message = TextEditingController();
  String _category = 'استفسار تقني';
  bool _sending = false;
  List<Map<String, dynamic>> _tickets = [];

  @override
  void initState() {
    super.initState();
    if (widget.service.userId != null) _loadTickets();
  }

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      20,
      10,
      20,
      MediaQuery.viewInsetsOf(context).bottom + 25,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'الدعم والمساعدة',
          style: TextStyle(fontWeight: FontWeight.w900, fontSize: 20),
        ),
        if (widget.service.userId != null) ...[
          const Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              'تذاكري السابقة',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          SizedBox(
            height: 100,
            child: _tickets.isEmpty
                ? const Center(
                    child: Text(
                      'لا توجد تذاكر سابقة',
                      style: TextStyle(color: muted, fontSize: 12),
                    ),
                  )
                : ListView.builder(
                    itemCount: _tickets.length,
                    itemBuilder: (_, index) {
                      final ticket = _tickets[index];
                      return ListTile(
                        dense: true,
                        title: Text(ticket['subject'] as String? ?? ''),
                        subtitle: Text(
                          '${ticket['status'] == 'resolved' ? 'تم الحل' : 'قيد المتابعة'}'
                          '${ticket['admin_reply'] == null ? '' : ' • رد الإدارة: ${ticket['admin_reply']}'}',
                        ),
                      );
                    },
                  ),
          ),
        ],
        const SizedBox(height: 15),
        DropdownButtonFormField<String>(
          initialValue: _category,
          decoration: const InputDecoration(labelText: 'نوع الطلب'),
          items: const [
            DropdownMenuItem(
              value: 'مشكلة في طلب',
              child: Text('مشكلة في طلب'),
            ),
            DropdownMenuItem(
              value: 'إبلاغ عن إعلان مخالف',
              child: Text('إبلاغ عن إعلان مخالف'),
            ),
            DropdownMenuItem(
              value: 'استفسار تقني',
              child: Text('استفسار تقني'),
            ),
            DropdownMenuItem(value: 'اقتراح', child: Text('اقتراح')),
          ],
          onChanged: (value) => setState(() => _category = value ?? _category),
        ),
        TextField(
          controller: _message,
          maxLines: 3,
          decoration: const InputDecoration(labelText: 'اكتب رسالتك'),
        ),
        const SizedBox(height: 10),
        FilledButton(
          onPressed: _sending ? null : _submit,
          style: FilledButton.styleFrom(backgroundColor: emerald),
          child: Text(_sending ? 'جارٍ الإرسال...' : 'إرسال تذكرة الدعم'),
        ),
        if (supportWhatsapp.isNotEmpty)
          OutlinedButton.icon(
            onPressed: _openSupportWhatsapp,
            icon: const Icon(Icons.chat_outlined),
            label: const Text('تواصل مباشر عبر واتساب'),
          ),
      ],
    ),
  );

  Future<void> _loadTickets() async {
    try {
      final tickets = await widget.service.fetchSupportTickets();
      if (mounted) setState(() => _tickets = tickets);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('تعذر تحميل التذاكر: $error')));
      }
    }
  }

  Future<void> _openSupportWhatsapp() async {
    if (supportWhatsapp.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('أضف رقم واتساب الدعم في SUPPORT_WHATSAPP'),
        ),
      );
      return;
    }
    final phone = supportWhatsapp.replaceAll(RegExp(r'[^0-9]'), '');
    final uri = Uri.parse('https://wa.me/$phone');
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication) &&
        mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('تعذر فتح واتساب')));
    }
  }

  Future<void> _submit() async {
    if (widget.service.userId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('سجّل الدخول لإرسال تذكرة الدعم')),
      );
      return;
    }
    if (_message.text.trim().isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('اكتب تفاصيل طلبك')));
      return;
    }
    setState(() => _sending = true);
    try {
      await widget.service.createSupportTicket(
        category: _category,
        message: _message.text.trim(),
      );
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('تعذر إرسال التذكرة: $error')));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }
}

class AdminSupportScreen extends StatefulWidget {
  const AdminSupportScreen({required this.service, super.key});

  final MarketService service;

  @override
  State<AdminSupportScreen> createState() => _AdminSupportScreenState();
}

class _AdminSupportScreenState extends State<AdminSupportScreen> {
  List<Map<String, dynamic>> _tickets = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final tickets = await widget.service.fetchAdminSupportTickets();
      if (mounted) setState(() => _tickets = tickets);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر تحميل تذاكر الدعم: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('إدارة تذاكر الدعم')),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _tickets.isEmpty
        ? const Center(child: Text('لا توجد تذاكر دعم حالياً'))
        : RefreshIndicator(
            onRefresh: _load,
            child: ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: _tickets.length,
              itemBuilder: (_, index) => _AdminTicketCard(
                key: ValueKey(_tickets[index]['id']),
                ticket: _tickets[index],
                service: widget.service,
                onUpdated: _load,
              ),
            ),
          ),
  );
}

class _AdminTicketCard extends StatefulWidget {
  const _AdminTicketCard({
    super.key,
    required this.ticket,
    required this.service,
    required this.onUpdated,
  });

  final Map<String, dynamic> ticket;
  final MarketService service;
  final Future<void> Function() onUpdated;

  @override
  State<_AdminTicketCard> createState() => _AdminTicketCardState();
}

class _AdminTicketCardState extends State<_AdminTicketCard> {
  late final TextEditingController _reply = TextEditingController(
    text: widget.ticket['admin_reply'] as String? ?? '',
  );
  late String _status = widget.ticket['status'] as String? ?? 'open';
  bool _saving = false;

  @override
  void dispose() {
    _reply.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Card(
    color: Colors.white,
    margin: const EdgeInsets.only(bottom: 12),
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.ticket['subject'] as String? ?? 'تذكرة دعم',
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          Text(
            widget.ticket['category'] as String? ?? '',
            style: const TextStyle(color: muted, fontSize: 12),
          ),
          const SizedBox(height: 8),
          Text(widget.ticket['message'] as String? ?? ''),
          DropdownButtonFormField<String>(
            initialValue: _status,
            decoration: const InputDecoration(labelText: 'حالة التذكرة'),
            items: const [
              DropdownMenuItem(value: 'open', child: Text('مفتوحة')),
              DropdownMenuItem(
                value: 'in_progress',
                child: Text('قيد المعالجة'),
              ),
              DropdownMenuItem(value: 'resolved', child: Text('تم الحل')),
            ],
            onChanged: _saving
                ? null
                : (value) => setState(() => _status = value ?? _status),
          ),
          TextField(
            controller: _reply,
            maxLines: 3,
            decoration: const InputDecoration(labelText: 'رد الإدارة'),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _saving ? null : _save,
              style: FilledButton.styleFrom(backgroundColor: emerald),
              child: Text(_saving ? 'جارٍ الحفظ...' : 'حفظ الرد والحالة'),
            ),
          ),
        ],
      ),
    ),
  );

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await widget.service.updateSupportTicket(
        ticketId: widget.ticket['id'] as String,
        status: _status,
        reply: _reply.text.trim(),
      );
      await widget.onUpdated();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('تعذر حفظ الرد: $error')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}

String formatPrice(num price) {
  final digits = price.round().toString();
  final buffer = StringBuffer();
  for (var index = 0; index < digits.length; index++) {
    if (index > 0 && (digits.length - index) % 3 == 0) buffer.write(',');
    buffer.write(digits[index]);
  }
  return buffer.toString();
}

class MarketCategory {
  const MarketCategory(this.name, this.icon);
  final String name;
  final IconData icon;
}

const categories = [
  MarketCategory('إلكترونيات وهواتف', Icons.devices_rounded),
  MarketCategory('سيارات ومركبات', Icons.directions_car_rounded),
  MarketCategory('أثاث ومنزل', Icons.chair_rounded),
  MarketCategory('أجهزة كهربائية', Icons.kitchen_rounded),
  MarketCategory('ملابس وأزياء', Icons.checkroom_rounded),
  MarketCategory('عدد وأدوات', Icons.handyman_rounded),
  MarketCategory('عقارات', Icons.apartment_rounded),
  MarketCategory('أخرى', Icons.category_rounded),
];

const governorates = [
  'بغداد',
  'البصرة',
  'نينوى',
  'أربيل',
  'السليمانية',
  'دهوك',
  'كركوك',
  'الأنبار',
  'صلاح الدين',
  'ديالى',
  'بابل',
  'كربلاء',
  'النجف',
  'واسط',
  'القادسية',
  'المثنى',
  'ذي قار',
  'ميسان',
];
