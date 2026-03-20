const express = require('express');
const cors = require('cors');
const multer = require('multer');
const dotenv = require('dotenv');
const fs = require('fs');
const path = require('path');
const { Readable } = require('stream');

dotenv.config();

const app = express();
const port = Number(process.env.PORT || 8080);
const geminiKey = process.env.GEMINI_API_KEY;
const assemblyAiKey = process.env.ASSEMBLYAI_API_KEY;

const allowedOrigins = (process.env.ALLOWED_ORIGINS || '')
  .split(',')
  .map((s) => s.trim())
  .filter(Boolean);

app.use(
  cors({
    origin(origin, callback) {
      if (!origin || allowedOrigins.length === 0 || allowedOrigins.includes(origin)) {
        callback(null, true);
        return;
      }
      callback(new Error('Origin not allowed by CORS'));
    },
  })
);
app.use(express.json({ limit: '1mb' }));

const uploadsDir = path.join(__dirname, '..', 'uploads');
if (!fs.existsSync(uploadsDir)) {
  fs.mkdirSync(uploadsDir, { recursive: true });
}

const upload = multer({
  dest: uploadsDir,
  limits: { fileSize: 60 * 1024 * 1024 },
});

function requireEnv(name, value) {
  if (!value) {
    const err = new Error(`${name} is not configured on the server`);
    err.statusCode = 500;
    throw err;
  }
}

function sendError(res, err) {
  const statusCode = err.statusCode || 500;
  res.status(statusCode).json({ error: err.message || 'Internal server error' });
}

app.get('/health', (_, res) => {
  res.json({ ok: true });
});

app.post('/ai/feedback', async (req, res) => {
  try {
    requireEnv('GEMINI_API_KEY', geminiKey);

    const transcript = String(req.body?.transcript || '');
    const userNotes = String(req.body?.userNotes || '');

    const prompt = `You are a speech coach.\nBased on this transcript: "${transcript}"\nAnd these user notes: "${userNotes}"\nProvide exactly 3 short, actionable bullet points (max 10 words each) for the user to improve in their NEXT session.\nAlso, provide 1 short motivational quote at the end.\nStrictly follow this format with the pipe separator:\n- Advice 1\n- Advice 2\n- Advice 3\n|\n"Quote" - Author`;

    const response = await fetch(
      `https://generativelanguage.googleapis.com/v1beta/models/gemini-flash-latest:generateContent?key=${geminiKey}`,
      {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          contents: [{ parts: [{ text: prompt }] }],
          generationConfig: {
            temperature: 0.7,
            maxOutputTokens: 200,
          },
        }),
      }
    );

    const data = await response.json();
    if (!response.ok) {
      return res.status(response.status).json({ error: data?.error || 'Gemini request failed' });
    }

    const text = data?.candidates?.[0]?.content?.parts?.[0]?.text || '';
    res.json({ feedback: text });
  } catch (err) {
    sendError(res, err);
  }
});

app.post('/ai/prompt', async (req, res) => {
  try {
    requireEnv('GEMINI_API_KEY', geminiKey);

    const topic = String(req.body?.topic || '').trim();
    if (!topic) {
      return res.status(400).json({ error: 'topic is required' });
    }

    const prompt = `You are a creative assistant for a speaking practice app.\nGenerate a single, short, open-ended speaking prompt (max 20 words) about the topic: "${topic}".\nMake it unique, reflective, and non-repetitive. Avoid generic advice.\nReturn only the prompt.`;

    const response = await fetch(
      `https://generativelanguage.googleapis.com/v1beta/models/gemini-flash-latest:generateContent?key=${geminiKey}`,
      {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          contents: [{ parts: [{ text: prompt }] }],
          generationConfig: {
            temperature: 0.9,
            topK: 20,
            topP: 0.95,
            maxOutputTokens: 60,
            candidateCount: 1,
          },
        }),
      }
    );

    const data = await response.json();
    if (!response.ok) {
      return res.status(response.status).json({ error: data?.error || 'Gemini request failed' });
    }

    const text = data?.candidates?.[0]?.content?.parts?.[0]?.text || '';
    res.json({ prompt: text.trim() });
  } catch (err) {
    sendError(res, err);
  }
});

app.post('/transcription/upload', upload.single('file'), async (req, res) => {
  try {
    requireEnv('ASSEMBLYAI_API_KEY', assemblyAiKey);

    if (!req.file || !req.file.path) {
      return res.status(400).json({ error: 'file is required' });
    }

    // Convert the Node file stream to a Web Stream for native fetch
    const fileStream = fs.createReadStream(req.file.path);
    const webStream = Readable.toWeb(fileStream);

    const response = await fetch('https://api.assemblyai.com/v2/upload', {
      method: 'POST',
      headers: {
        authorization: assemblyAiKey,
        'content-type': req.file.mimetype || 'audio/wav',
      },
      body: webStream,
      duplex: 'half' // Required when body is a ReadableStream in Node.js
    });

    const data = await response.json();
    
    // Clean up the temporary file from disk asynchronously
    fs.unlink(req.file.path, (err) => {
      if (err) console.error("Failed to delete temp file:", err);
    });

    if (!response.ok) {
      return res.status(response.status).json({ error: data?.error || 'AssemblyAI upload failed' });
    }

    res.json({ upload_url: data.upload_url });
  } catch (err) {
    if (req.file && req.file.path) {
      fs.unlink(req.file.path, () => {});
    }
    sendError(res, err);
  }
});

app.post('/transcription/create', async (req, res) => {
  try {
    requireEnv('ASSEMBLYAI_API_KEY', assemblyAiKey);

    const audioUrl = String(req.body?.audio_url || '').trim();
    if (!audioUrl) {
      return res.status(400).json({ error: 'audio_url is required' });
    }

    const response = await fetch('https://api.assemblyai.com/v2/transcript', {
      method: 'POST',
      headers: {
        authorization: assemblyAiKey,
        'content-type': 'application/json',
      },
      body: JSON.stringify({
        audio_url: audioUrl,
        disfluencies: Boolean(req.body?.disfluencies ?? true),
        speaker_labels: Boolean(req.body?.speaker_labels ?? true),
      }),
    });

    const data = await response.json();
    if (!response.ok) {
      return res.status(response.status).json({ error: data?.error || 'AssemblyAI transcript create failed' });
    }

    res.json({ id: data.id });
  } catch (err) {
    sendError(res, err);
  }
});

app.get('/transcription/:id', async (req, res) => {
  try {
    requireEnv('ASSEMBLYAI_API_KEY', assemblyAiKey);

    const id = String(req.params.id || '').trim();
    if (!id) {
      return res.status(400).json({ error: 'transcript id is required' });
    }

    const response = await fetch(`https://api.assemblyai.com/v2/transcript/${id}`, {
      headers: { authorization: assemblyAiKey },
    });

    const data = await response.json();
    if (!response.ok) {
      return res.status(response.status).json({ error: data?.error || 'AssemblyAI transcript fetch failed' });
    }

    res.json(data);
  } catch (err) {
    sendError(res, err);
  }
});

app.listen(port, () => {
  console.log(`Sonority backend listening on port ${port}`);
});
