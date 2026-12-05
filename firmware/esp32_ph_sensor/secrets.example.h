#pragma once
// Copy to ignored secrets.h and configure a dedicated Firebase ph_device account.
// Never commit Wi-Fi/device passwords, ID tokens or privileged credentials.
#define WIFI_SSID "YOUR_WIFI_SSID"
#define WIFI_PASSWORD "YOUR_WIFI_PASSWORD"
#define FIREBASE_API_KEY "YOUR_FIREBASE_PUBLIC_API_KEY"
#define FIREBASE_DATABASE_URL "https://fish-freshness-monitor-default-rtdb.asia-southeast1.firebasedatabase.app"
#define DEVICE_EMAIL "YOUR_DEVICE_EMAIL"
#define DEVICE_PASSWORD "YOUR_DEVICE_PASSWORD"
// Must match the Firebase Auth UID of DEVICE_EMAIL exactly.
#define DEVICE_UID "YOUR_DEVICE_UID"
