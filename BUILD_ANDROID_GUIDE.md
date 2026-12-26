# Prism Pop — Android Build Guide (v1.0.8 / Package: com.sajib.prism_pop)

এই ZIP-এ আপনার আপগ্রেডেড **Prism Pop** গেমের সম্পূর্ণ সোর্স কোড, 3D আইকন, ব্যাকড্রপ আর্ট, সাউন্ড ইঞ্জিন এবং Android Capacitor কনফিগারেশন দেওয়া আছে।

## Android APK / AAB তৈরি করার সহজ ধাপ:

1. ZIP file টি Extract করুন।
2. কম্পিউটারে **Node.js (v20+)** এবং **Android Studio** ইনস্টল করা থাকতে হবে।
3. টার্মিনালে প্রোজেক্ট ফোল্ডারে গিয়ে নিচের কমান্ডগুলো একে একে চালান:

```bash
npm install
npm run build
npm run android:init
npm run android:sync
npm run android:open
```

4. Android Studio ওপেন হলে:
   - `android/app/build.gradle` ফাইলে `versionCode` বাড়িয়ে `9` ও `versionName "1.0.8"` করুন।
   - আপনার Play Store রিলিজ keystore দিয়ে **Build → Generate Signed Bundle / APK** সিলেক্ট করুন।
   - Play Store-এর জন্য **AAB** এবং সরাসরি ফোনে ইনস্টলের জন্য **APK** বানান।

## Firebase ও AdMob পুনরায় যুক্ত করতে:
- `android/app/google-services.json` আপনার Firebase Console থেকে ডাউনলোড করে `android/app/` ফোল্ডারে রাখুন।
- `android-setup/AndroidManifest.snippet.xml` দেখে `INTERNET`, `VIBRATE`, `POST_NOTIFICATIONS` এবং AdMob App ID যুক্ত করুন।
- পাবলিশ করার আগে Google test AdMob ID পরিবর্তন করে আপনার আসল AdMob ID বসান।
- `android-setup/play_store_icon.jpg` ছবিটি Android Adaptive Icon ও Play Store আইকন হিসেবে ব্যবহার করতে পারবেন।

---
Package ID: `com.sajib.prism_pop`
Version: `1.0.8` (Build 9)
