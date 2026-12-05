class Product {
  const Product({
    required this.id,
    required this.title,
    required this.description,
    required this.price,
    required this.condition,
    required this.status,
    this.isNegotiable = false,
    required this.governorate,
    required this.district,
    required this.category,
    required this.sellerName,
    this.sellerId,
    this.sellerPhone,
    required this.image,
    required this.images,
    required this.timeAgo,
  });

  final String id;
  final String title;
  final String description;
  final num price;
  final String condition;
  final String status;
  final bool isNegotiable;
  final String governorate;
  final String district;
  final String category;
  final String sellerName;
  final String? sellerId;
  final String? sellerPhone;
  final String image;
  final List<String> images;
  final String timeAgo;

  factory Product.fromMap(Map<String, dynamic> map) {
    final images = (map['images'] as List<dynamic>? ?? const [])
        .whereType<String>()
        .toList();
    final category = map['categories'] as Map<String, dynamic>?;
    final seller = map['profiles'] as Map<String, dynamic>?;
    final createdAt = DateTime.tryParse(map['created_at'] as String? ?? '');
    return Product(
      id: map['id'] as String,
      title: map['title'] as String? ?? '',
      description: map['description'] as String? ?? '',
      price: map['price'] as num? ?? 0,
      condition: map['condition'] as String? ?? 'used',
      status: map['status'] as String? ?? 'active',
      isNegotiable: map['is_negotiable'] as bool? ?? false,
      governorate: map['governorate'] as String? ?? '',
      district: map['district'] as String? ?? '',
      category: category?['name_ar'] as String? ?? 'أخرى',
      sellerName: seller?['full_name'] as String? ?? 'بائع سوق البياع',
      sellerId: map['seller_id'] as String?,
      sellerPhone: seller != null && seller['phone_public'] == true
          ? seller['phone'] as String?
          : null,
      image: images.isNotEmpty ? images.first : '',
      images: images,
      timeAgo: createdAt == null ? 'حديثاً' : formatTimeAgo(createdAt),
    );
  }
}

String formatTimeAgo(DateTime createdAt, {DateTime? now}) {
  final difference = (now ?? DateTime.now()).difference(createdAt.toLocal());
  if (difference.isNegative || difference.inMinutes == 0) return 'الآن';
  if (difference.inMinutes < 60) return 'قبل ${difference.inMinutes} دقيقة';
  if (difference.inHours < 24) return 'قبل ${difference.inHours} ساعة';
  if (difference.inDays < 7) return 'قبل ${difference.inDays} يوم';
  return '${createdAt.day}/${createdAt.month}/${createdAt.year}';
}

const demoProducts = <Product>[
  Product(
    id: '32a31e9e-04fb-46b4-bdad-5ad32a66a101',
    title: 'آيفون 14 برو ماكس',
    description: 'جهاز نظيف جداً، استخدام خفيف، مع العلبة والشاحن الأصلي.',
    price: 850000,
    condition: 'used',
    status: 'active',
    governorate: 'بغداد',
    district: 'الكرادة',
    category: 'إلكترونيات وهواتف',
    sellerName: 'علي الكرادي',
    image: 'https://images.unsplash.com/photo-1678652197831-2d180705cd2c?w=900',
    images: [
      'https://images.unsplash.com/photo-1678652197831-2d180705cd2c?w=900',
      'https://images.unsplash.com/photo-1592750475338-74b7b21085ab?w=900',
    ],
    timeAgo: 'قبل ساعة',
  ),
  Product(
    id: '32a31e9e-04fb-46b4-bdad-5ad32a66a102',
    title: 'ساعة ذكية Apple Watch',
    description: 'ساعة جديدة بالكرتون، أصلية وتدعم جميع الميزات.',
    price: 225000,
    condition: 'new',
    status: 'active',
    governorate: 'البصرة',
    district: 'العشار',
    category: 'إلكترونيات وهواتف',
    sellerName: 'سارة البصرية',
    image: 'https://images.unsplash.com/photo-1546868871-7041f2a55e12?w=900',
    images: ['https://images.unsplash.com/photo-1546868871-7041f2a55e12?w=900'],
    timeAgo: 'قبل ساعتين',
  ),
  Product(
    id: '32a31e9e-04fb-46b4-bdad-5ad32a66a103',
    title: 'كنبة صالة أنيقة',
    description: 'كنبة مريحة بحالة ممتازة، مناسبة لصالة البيت.',
    price: 400000,
    condition: 'used',
    status: 'active',
    governorate: 'أربيل',
    district: 'عنكاوا',
    category: 'أثاث ومنزل',
    sellerName: 'دار أربيل',
    image: 'https://images.unsplash.com/photo-1555041469-a586c61ea9bc?w=900',
    images: ['https://images.unsplash.com/photo-1555041469-a586c61ea9bc?w=900'],
    timeAgo: 'قبل ٣ ساعات',
  ),
  Product(
    id: '32a31e9e-04fb-46b4-bdad-5ad32a66a104',
    title: 'سماعات لاسلكية جديدة',
    description: 'سماعات بلوتوث بجودة صوت ممتازة، جديدة وغير مستخدمة.',
    price: 78000,
    condition: 'new',
    status: 'active',
    governorate: 'نينوى',
    district: 'الموصل',
    category: 'إلكترونيات وهواتف',
    sellerName: 'محمد الموصلي',
    image: 'https://images.unsplash.com/photo-1505740420928-5e560c06d30e?w=900',
    images: [
      'https://images.unsplash.com/photo-1505740420928-5e560c06d30e?w=900',
    ],
    timeAgo: 'قبل ٤ ساعات',
  ),
  Product(
    id: '32a31e9e-04fb-46b4-bdad-5ad32a66a105',
    title: 'طاولة قهوة خشبية',
    description: 'طاولة خشب متينة بتصميم عصري، حالة ممتازة.',
    price: 95000,
    condition: 'used',
    status: 'active',
    governorate: 'كربلاء',
    district: 'حي الحسين',
    category: 'أثاث ومنزل',
    sellerName: 'أبو زينب',
    image: 'https://images.unsplash.com/photo-1499933374294-4584851497cc?w=900',
    images: [
      'https://images.unsplash.com/photo-1499933374294-4584851497cc?w=900',
    ],
    timeAgo: 'أمس',
  ),
  Product(
    id: '32a31e9e-04fb-46b4-bdad-5ad32a66a106',
    title: 'كاميرا احترافية Canon',
    description: 'كاميرا تصوير احترافية مع عدسة وملحقاتها، نظيفة جداً.',
    price: 620000,
    condition: 'used',
    status: 'active',
    governorate: 'السليمانية',
    district: 'مركز المدينة',
    category: 'إلكترونيات وهواتف',
    sellerName: 'عمر سليماني',
    image: 'https://images.unsplash.com/photo-1516035069371-29a1b244cc32?w=900',
    images: [
      'https://images.unsplash.com/photo-1516035069371-29a1b244cc32?w=900',
    ],
    timeAgo: 'أمس',
  ),
];
