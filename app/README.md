# app

A new Flutter project.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Lab: Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Cookbook: Useful Flutter samples](https://docs.flutter.dev/cookbook)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.

## Backend Configuration (Required)

This app now routes AI and transcription through your backend so provider API
keys are never shipped in the mobile client.

Run with a backend URL:

```bash
flutter run --dart-define=APP_BACKEND_URL=https://your-backend.example.com
```

Expected backend endpoints:

- `POST /ai/feedback`
- `POST /ai/prompt`
- `POST /transcription/upload`
- `POST /transcription/create`
- `GET /transcription/:id`
