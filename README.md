# CacaoGrade AI
## Cacao Bean Fermentation Stage Classification and Quality Assessment System

CacaoGrade AI is a web-based system designed to help assess cacao bean fermentation stages through image classification using a Convolutional Neural Network (CNN). The system combines a Flutter web application, FastAPI backend, CNN inference service, and PostgreSQL database to support cacao fermentation assessment and record management.

## Group Members

- Rico D. Respecia
- Ashley C. Cuarenta
- Princess Ivony P. Castillo

## Technology Stack

| Component | Technology |
|---|---|
| Frontend | Flutter Web, Dart |
| Backend API | FastAPI, Python |
| CNN Service | FastAPI, Python |
| Machine Learning Model | CNN, MobileNetV3 |
| Model Runtime | ONNX Runtime |
| Database | PostgreSQL |
| API Server | Uvicorn |
| Authentication | JWT |
| Image Processing | Pillow, NumPy |
| AI Quality Notes | Groq API |

## Key Features

- Cacao bean fermentation stage classification using a CNN
- Image validation before classification
- Fermentation stage assessment
- AI-assisted quality notes
- Farmer account management
- Batch and classification record management
- Administrative dashboard
- Classification history and reports
- Web-based system interface

## AI Components

### CNN-Based Fermentation Classification

The system uses a Convolutional Neural Network (CNN) based on MobileNetV3 to classify cacao bean images according to their fermentation stages.

The classification categories are:

- Unfermented
- Partially Fermented
- Well Fermented
- Over Fermented

The trained model is used by the CNN service to process submitted images and return classification results.

### Image Validation

An image validation component is used to assess whether submitted images are suitable for the system's image classification process. This helps reduce the processing of images that are not appropriate for cacao bean classification.

### AI-Assisted Quality Notes

CacaoGrade AI integrates the Groq API through the backend using the `openai/gpt-oss-20b` model to generate explanatory quality notes based on classification-related information.

The CNN remains responsible for the fermentation stage classification. The Groq integration is used for generating explanatory text and does not replace the CNN classification process.

## System Architecture

The system consists of the following components:

1. **Flutter Web Application** – Provides the user interface for farmers and administrators.
2. **Backend API** – Handles authentication, application logic, database operations, and communication between system components.
3. **CNN Service** – Processes validated images and performs fermentation stage classification.
4. **PostgreSQL Database** – Stores system data, user accounts, batch information, and classification records.
5. **Groq API Integration** – Generates AI-assisted quality notes through the backend.

```mermaid
flowchart TD
    A[Farmer / Admin] --> B[Flutter Web Application]
    B --> C[FastAPI Backend]
    C --> D[PostgreSQL Database]
    C --> E[Image Validation]
    E --> F[CNN Inference Service]
    F --> G[MobileNetV3 CNN]
    G --> H[Classification Result]
    H --> C
    C --> I[Groq API]
    I --> J[AI-Assisted Quality Notes]
    C --> B
```

## CNN Model Evaluation

The CNN model was evaluated using an evaluation dataset to assess its performance in classifying cacao bean fermentation stages.

| Metric | Result |
|---|---:|
| Evaluation Images | 267 |
| Correct Predictions | 237 |
| Incorrect Predictions | 30 |
| Accuracy | 88.76% |
| Macro F1-Score | 85.22% |

The evaluation results indicate the model's classification performance on the evaluated dataset. Performance may vary depending on image quality, lighting conditions, sample characteristics, and other factors that may differ from the images used during model development and evaluation.

Further evaluation using additional cacao bean samples and different image acquisition conditions is recommended.

## Image Validator Evaluation

The image validator was evaluated using a separate test set to assess its ability to distinguish acceptable cacao-related images from images that should not proceed to classification.

The reported test results indicate successful rejection performance on the evaluated test dataset. However, these results should not be interpreted as a guarantee of performance on all possible images or real-world conditions.

## Evaluation Limitations

- The evaluation results are based on the datasets used during testing.
- Performance may vary when the system encounters images with different lighting, backgrounds, camera quality, or cacao bean characteristics.
- Additional testing using more diverse cacao bean samples is recommended.
- The classification results should be interpreted as system-assisted assessments rather than definitive laboratory measurements.

## Project Structure

```text
Cacao/
├── backend/
│   └── Main API and authentication
├── cnn_service/
│   └── CNN inference service
├── certs/
│   └── Local TLS certificates
├── database/
│   ├── migrations/
│   │   └── SQL database migrations
│   └── README.md
├── docs/
│   ├── README.md
│   ├── api.md
│   └── architecture.md
├── frontend/
│   ├── assets/
│   ├── lib/
│   │   ├── constants/
│   │   ├── models/
│   │   ├── providers/
│   │   ├── reports/
│   │   ├── routes/
│   │   ├── screens/
│   │   ├── services/
│   │   └── widgets/
│   ├── test/
│   └── README.md
├── .env.example
├── .gitignore
├── RUN.bat
├── RUN_CNN.bat
├── RUN_FLUTTER.bat
├── RUN_SSL.bat
├── RUN_CNN_SSL.bat
├── RUN_FLUTTER_SSL.bat
└── README.md
```

## Requirements

Install the following before running the project:

- Python compatible with the project's dependencies
- Flutter SDK
- Google Chrome
- PostgreSQL
- Git

Make sure Python and Flutter are available from your terminal. PostgreSQL must be running and the database connection must be configured before starting the backend.

## Configuration

The project uses environment variables from a root-level `.env` file.

Create your local environment file in PowerShell:

```powershell
Copy-Item .env.example .env
```

Edit `.env` if your local PostgreSQL username, password, database, or service URLs differ from the defaults.

### Important Environment Variables

| Variable | Purpose |
|---|---|
| `API_BASE_URL` | Base URL of the backend API |
| `DATABASE_URL` | PostgreSQL connection string |
| `CNN_SERVICE_URL` | CNN prediction endpoint |
| `GROQ_API_KEY` | Backend-only Groq API key for AI Quality Notes |
| `JWT_SECRET` | JWT signing key |
| `CLOUD_STORAGE_BUCKET` | Optional cloud storage configuration |

AI Quality Notes are generated by the FastAPI backend through the Groq Python SDK using the `openai/gpt-oss-20b` model.

Set `GROQ_API_KEY` in `.env` and keep it out of Flutter, client-side configuration, logs, and Git.

The CNN remains responsible for classification, while Groq generates explanatory text.

### Default Local Service URLs

| Service | URL |
|---|---|
| Backend | http://127.0.0.1:8000 |
| CNN Service | http://127.0.0.1:8001 |

Do not commit `.env`, private keys, generated secrets, or other sensitive configuration.

## Database Setup

1. Install and start PostgreSQL.
2. Create the `cacao_gradeai` database.
3. Configure your database credentials in `.env`.
4. Apply the database migration using `psql`.

```powershell
psql $env:DATABASE_URL -f .\database\migrations\0001_init.sql
```

If PostgreSQL does not recognize `psql` in PowerShell, use the PostgreSQL SQL Shell or provide the full path to `psql.exe`.

For additional schema information, see `database/README.md`.

## Install Backend Dependencies

Open PowerShell in the project root:

```powershell
cd backend
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
cd ..
```

## Install CNN Service Dependencies

From the project root:

```powershell
cd cnn_service
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
cd ..
```

The CNN service also requires the appropriate trained model files for inference. Check `cnn_service/model/README.md` for model placement and requirements.

## Run the System

Use separate terminal windows to start the services. Leave each service terminal running while using the application.

### 1. Start the CNN Service

Double-click `RUN_CNN.bat` or execute:

```powershell
.\RUN_CNN.bat
```

The CNN service uses port `8001`.

### 2. Start the Backend API

Double-click `RUN.bat` or execute:

```powershell
.\RUN.bat
```

The backend uses port `8000`.

API Documentation:

http://127.0.0.1:8000/docs

Health Check:

http://127.0.0.1:8000/health

### 3. Start the Flutter Web Application

Double-click `RUN_FLUTTER.bat` or open another terminal:

```powershell
cd frontend
flutter pub get
flutter run -d chrome --web-port=3000 --dart-define=CACAO_API=http://127.0.0.1:8000
```

The frontend requires Flutter and Google Chrome.

For additional frontend setup details, see `frontend/README.md`.

## HTTPS Development Setup

The repository includes separate launch scripts for HTTPS development:

- `RUN_CNN_SSL.bat`
- `RUN_SSL.bat`
- `RUN_FLUTTER_SSL.bat`

Generate a local development certificate if needed. From the project root:

```powershell
cd backend
.\.venv\Scripts\python.exe make_cert.py
cd ..
```

Then start the CNN service, backend, and Flutter client using their respective SSL scripts.

The development certificate is self-signed and intended for local testing. Do not use it as a production certificate.

## Documentation

| File | Description |
|---|---|
| `docs/README.md` | Documentation index and environment configuration |
| `docs/api.md` | API endpoints, responses, and authorization rules |
| `docs/architecture.md` | System architecture and component responsibilities |
| `database/README.md` | Database schema and migration details |
| `frontend/README.md` | Flutter application setup |
| `cnn_service/model/README.md` | CNN model files and requirements |

## Security Notes

- Keep `.env` and private signing keys out of version control.
- Use a strong, unique JWT signing key in shared or deployed environments.
- Use HTTPS with a trusted certificate when deploying publicly.
- Configure PostgreSQL credentials securely.
- Do not expose development credentials or test accounts in a public deployment.
- Keep API keys server-side and never embed them in the Flutter application.

## Troubleshooting

### Backend Cannot Connect to PostgreSQL

Check that PostgreSQL is running, the database exists, and `DATABASE_URL` contains the correct connection details.

### CNN Service Cannot Make Predictions

Check that the CNN service dependencies are installed, the required model files are available, and the service is running on port `8001`.

### Flutter Cannot Connect to Backend

Check that the backend is running and that `CACAO_API` points to the correct backend URL.

### Flutter Is Not Recognized

Install Flutter, add its `bin` directory to the system PATH, and open a new terminal.

---

This project was developed for academic purposes. Configure credentials, certificates, and service URLs appropriately before deployment.
