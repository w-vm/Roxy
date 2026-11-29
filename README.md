# Roxy

تطبيق قراءة مانقا / مانهوا / روايات. هذي النسخة الأولى: التصميم النهائي داخل Capacitor.

## الهيكل
```
roxy/
├─ www/                  الواجهة (تصميمك كما هو)
│  ├─ index.html
│  └─ rt/                مكتبات التشغيل (React + runtime)
├─ capacitor.config.json  إعدادات التطبيق (الاسم و appId)
├─ package.json
└─ .github/workflows/     (تضيفها يدويًا: unpack / pages / ios)
```

## الخطوات
1. أنشئ مستودع جديد على GitHub (فاضي) واسمه roxy.
2. ارفع ملف `roxy-project.zip` للمستودع: Add file > Upload files. لا تفكه.
3. أنشئ الملفات الثلاثة يدويًا: Add file > Create new file.
   اكتب المسار في خانة الاسم مثل `.github/workflows/unpack.yml` والصق المحتوى.
   - .github/workflows/unpack.yml
   - .github/workflows/pages.yml
   - .github/workflows/ios.yml
4. تبويب Actions > "Unpack project zip" > Run workflow. يفك الملفات ويحذف الـ zip.
5. Settings > Pages > Source: **GitHub Actions**.
6. Actions > "Deploy preview (GitHub Pages)" > Run workflow. بعدها يطلع رابط المعاينة، افتحه في Safari.
7. Actions > "Build iOS" > Run workflow. ضع رابط Pages في خانة server_url (اختياري، يخلي التطبيق يتحدث بدون إعادة تنزيل).
8. حمّل Roxy.ipa من Artifacts ووقّعه بشهادتك على جوالك.

بعد الخطوة 6 أي تعديل ترفعه على main يتحدث في رابط المعاينة تلقائيًا.

## تغيير الاسم
عدّل `appId` و `appName` في capacitor.config.json قبل أول بناء.
