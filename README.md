# بناء الـ APK
مفاتيح Firebase مدمجة بالتطبيق، لا تحتاج أسرار.
1. ارفع كل الملفات على مستودع GitHub.
2. إذا ما ظهر مجلد .github: أنشئ ملف باسم .github/workflows/build.yml والصق فيه محتوى build_workflow.yml
3. Actions > Build APK > Run workflow، ثم نزّل app-apk من Artifacts.
