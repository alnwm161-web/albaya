# سوق البياع

تطبيق Flutter عربي باتجاه RTL لبيع وشراء المنتجات في العراق. يعمل بمعاينة محلية ببيانات عراقية، ويتصل بـ Supabase عند تمرير إعدادات المشروع.

## الموقع المباشر

https://alnwm161-web.github.io/albaya/

## نشر نسخة الويب

ينشر GitHub Actions تطبيق Flutter Web تلقائياً عند الدفع إلى فرع `main`. لإعداد النشر:

1. من `Settings > Pages` اختر `GitHub Actions` كمصدر البناء والنشر.
2. من `Settings > Secrets and variables > Actions` أضف السرّين `SUPABASE_URL` و`SUPABASE_ANON_KEY` باستخدام عنوان المشروع ومفتاح النشر العام من Supabase. لا تستخدم مفتاح `service_role` أو `sb_secret`.

ينتج البناء نسخة Release مع مسار GitHub Pages الصحيح، ويضم صفحات الخصوصية وحذف الحساب الموجودة في `web/`.

## التشغيل

```powershell
flutter pub get
flutter run --dart-define-from-file=supabase.local.env
```

تم إعداد `supabase.local.env` محلياً ويُستثنى من Git؛ لا ترفعه للمستودع. شغّل من VS Code باستخدام إعداد «سوق البياع (Supabase)» أو بالأمر أعلاه. للتوزيع، مرر إعدادات مشروع الإنتاج عبر `--dart-define` أو ملف إعداد خاص ببيئة البناء. أضف `--dart-define=SUPPORT_WHATSAPP=9647...` عند ضبط رقم الدعم. لا تضع مفتاح `service_role` أو `sb_secret` في تطبيق العميل.

## إصدار الإنتاج

أيقونة Google Play بحجم 512×512: `assets/store/play-store-icon-512.png`. يظهر زر واتساب الدعم فقط عند تمرير `SUPPORT_WHATSAPP`؛ وإلا تبقى تذاكر الدعم داخل التطبيق متاحة.

يتوقف التطبيق في وضع Release إذا لم تُمرر إعدادات Supabase. مثال بناء Android App Bundle:

```powershell
flutter build appbundle --release `
  --dart-define=APP_ENV=production `
  --dart-define=SUPABASE_URL=https://YOUR_PROJECT.supabase.co `
  --dart-define=SUPABASE_ANON_KEY=YOUR_PUBLISHABLE_KEY `
  --dart-define=SUPPORT_WHATSAPP=9647XXXXXXXXX
```

أنشئ مفتاح رفع Android ثم خزّن بياناته محلياً في `android/key.properties` اعتماداً على `android/key.properties.example`:

```powershell
keytool -genkeypair -v -keystore android/upload-keystore.jks `
  -keyalg RSA -keysize 2048 -validity 10000 -alias upload
```

هذا الملف ومفاتيح keystore مستثناة من Git. احتفظ بنسخة احتياطية آمنة من keystore وكلمات مروره؛ فقدانها قد يمنع تحديث التطبيق المنشور. يتطلب النشر على iOS أيضاً إعداد شهادة التوزيع وملف provisioning في Apple Developer.

## إعداد Supabase

شغّل ملفات `supabase/migrations/` بالترتيب في SQL Editor:

1. `202612050001_marketplace.sql` ينشئ الجداول والفهارس وبيانات الأقسام وسياسات RLS وbucket الصور وRealtime.
2. `202612050002_launch_readiness.sql` يضيف تحديثات التوصيل، الموافقة الاختيارية على إظهار رقم البائع (ولا يكشف رقم الهاتف مباشرة عبر جدول الملفات)، حذف الحساب مع تنقيح سجل الطلبات، وإدارة تذاكر الدعم بصلاحيات مقيدة.

أضف عنوان التطبيق المنشور إلى إعدادات Auth المسموح بها، واضبط مزود SMS والبريد وتأكيد الحساب حسب سياسة المشروع.

لتفعيل تسجيل الدخول برمز SMS، فعّل `Phone` من `Authentication > Sign In / Providers`، ثم اضبط مزود SMS في إعدادات Auth. التطبيق يرسل الرمز عند اختيار الهاتف في شاشة الدخول، ويشترط أن يكون الرقم بصيغة عراقية أو دولية؛ أرقام العراق المحلية تُحوّل تلقائياً إلى `+964`. لا يُنشأ حساب جديد من شاشة الدخول، ويظل إنشاء الحساب متاحاً من تبويب «حساب جديد». يلزم إعداد بيانات مزود SMS في لوحة Supabase حتى تصل الرسائل فعلياً.

### تسجيل الدخول عبر Facebook

فعّل Facebook من `Authentication > Sign In / Providers` في Supabase، ثم أدخل Facebook App ID وApp Secret. في إعدادات Facebook Login أضف عنوان إعادة التوجيه التالي ضمن `Valid OAuth Redirect URIs`:

```text
https://tufabxtvdlotkdsquutf.supabase.co/auth/v1/callback
```

اسمح أيضاً بعنوان التطبيق التالي في `Authentication > URL Configuration > Redirect URLs` في Supabase:

```text
souq-albayaa://login-callback/
```

على الويب يعود OAuth إلى عنوان الصفحة الحالية. لا تضع Facebook App Secret في التطبيق أو المستودع.

### منح صلاحية الإدارة

يسجل المسؤول الدخول بالطريقة نفسها (البريد أو الهاتف وكلمة المرور). بعد ذلك، أضف UUID حسابه يدوياً من Supabase SQL Editor إلى قائمة السماح؛ لا تمنح صلاحيات الإدارة من التطبيق:

```sql
insert into public.app_admins (user_id)
select id from auth.users
where email = 'ADMIN_EMAIL' or phone = '+9647XXXXXXXXX'
on conflict (user_id) do nothing;
```

لا يظهر رابط لوحة التذاكر إلا للحسابات المدرجة. سياسات RLS تمنع المستخدمين الآخرين من قراءة التذاكر أو الرد عليها.

طبقة الاتصال في `lib/services/supabase/market_service.dart` توفر تحميل الإعلانات مع ترقيم الصفحات، المحفوظات، إنشاء إعلان وطلب، تسجيل الدخول/إنشاء الحساب، واشتراك Realtime للإعلانات. دون إعداد Supabase تظهر بيانات تجريبية ولا تُحفظ التغييرات بعد إغلاق التطبيق.

## سياسة الخصوصية

الرابط العام للسياسة العربية: https://alnwm161-web.github.io/albaya/privacy.html

صفحة طلب حذف الحساب والبيانات (تُستخدم أيضاً في Google Play Console):
https://alnwm161-web.github.io/albaya/delete-account.html

يمكن طلب الحذف من التطبيق أو عبر البريد العام `alnwm161@gmail.com`. تُزال بيانات
الحساب والصور فور تنفيذ الطلب، وتُحذف السجلات المنقّحة خلال 12 شهراً. شغّل
الترحيل `202612050003_account_deletion_retention.sql` لتفعيل التنظيف الدوري في
قاعدة البيانات.

## الاختبارات

```powershell
flutter test
flutter analyze
```
