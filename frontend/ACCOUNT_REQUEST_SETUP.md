# CacaoGrade AI account request frontend integration

This update adds:

- A public **Request an Account** action on the landing page (desktop navbar, mobile drawer, and hero section).
- A request form for Cooperative Staff (`staff`), Buyer (`buyer`), and Extension Worker (`extension_worker`). Farmer self-registration and Google Sign-In remain on the existing auth flow.
- An **Account Requests** section in the administrator dashboard to list, approve, or reject requests.
- Approval calls the backend endpoint that sends the Gmail invitation.
- Invitation links containing `?token=...` open the set-password dialog, which calls `POST /api/auth/set-password`.

## Run locally

1. Keep the FastAPI backend running at `http://127.0.0.1:8000`.
2. In the Flutter frontend folder, run:

   ```powershell
   flutter pub get
   flutter analyze
   flutter run -d chrome --web-port 61093
   ```

3. The backend `.env` should contain:

   ```env
   FRONTEND_BASE_URL=http://localhost:61093
   ```

4. Open the landing page and select **Request an Account**. Submit a test request using an email inbox you control.
5. Sign in as administrator, open **Account Requests**, and approve the pending request. The applicant should receive the invitation email.
6. Open the invitation link in the same browser/computer while the Flutter web server is running. Set a password, then sign in using the new account.

## Notes

- The API base URL remains controlled by `CACAO_API` in `lib/constants/app_constants.dart`; its current default is `http://127.0.0.1:8000`.
- The invitation URL is local-development-only while `FRONTEND_BASE_URL` points to localhost. For other devices or production, replace it with the deployed HTTPS frontend URL.
- Run `flutter analyze` on the Windows development machine before relying on this build. The current editing environment does not have the Flutter SDK available, so a local analyzer run is still required.
