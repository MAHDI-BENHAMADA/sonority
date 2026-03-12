# Sonority Backend

This backend keeps provider API keys on the server and exposes app-safe endpoints.

## Endpoints

- `POST /ai/feedback`
- `POST /ai/prompt`
- `POST /transcription/upload`
- `POST /transcription/create`
- `GET /transcription/:id`

## Setup

1. Install dependencies:

```bash
npm install
```

2. Create `.env` from `.env.example` and set values:

- `GEMINI_API_KEY`
- `ASSEMBLYAI_API_KEY`
- Optional: `ALLOWED_ORIGINS`

3. Run server:

```bash
npm start
```

Default URL is `http://localhost:8080`.

## Flutter/App integration

When you install Flutter later, run app with:

```bash
flutter run --dart-define=APP_BACKEND_URL=http://localhost:8080
```

For production:

```bash
flutter run --dart-define=APP_BACKEND_URL=https://your-backend.example.com
```
