
import os
import smtplib
import ssl

from email.message import EmailMessage
from envfile import load_env


# Load credentials from the existing Cacao/.env file.
load_env()


def send_email(
    recipient: str,
    subject: str,
    body: str,
) -> bool:
    """
    Send a plain-text email using Gmail SMTP.
    """

    smtp_host = os.getenv("SMTP_HOST")
    smtp_port = os.getenv("SMTP_PORT")
    smtp_email = os.getenv("SMTP_EMAIL")
    smtp_password = os.getenv("SMTP_PASSWORD")

    if not all([
        smtp_host,
        smtp_port,
        smtp_email,
        smtp_password,
    ]):
        raise RuntimeError(
            "Gmail SMTP configuration is incomplete."
        )

    message = EmailMessage()
    message["From"] = smtp_email
    message["To"] = recipient
    message["Subject"] = subject
    message.set_content(body)

    try:
        context = ssl.create_default_context()

        with smtplib.SMTP(
            smtp_host,
            int(smtp_port),
            timeout=20,
        ) as server:

            server.ehlo()
            server.starttls(context=context)
            server.ehlo()

            server.login(
                smtp_email,
                smtp_password,
            )

            server.send_message(message)

        return True

    except Exception:
        # Do not expose SMTP credentials in error messages.
        raise RuntimeError(
            "Unable to send email. Check Gmail SMTP configuration."
        ) from None


def send_password_reset_email(
    recipient: str,
    reset_url: str,
    ttl_minutes: int | float,
) -> bool:
    """Deliver a single-use password-reset link.

    Credentials stay inside send_email(); this helper only formats the message
    and leaves error handling credential-safe.
    """
    minutes = max(1, int(ttl_minutes))
    body = (
        "We received a request to reset your Cacao Grade AI password.\n\n"
        f"Open this link within {minutes} minutes to choose a new password:\n"
        f"{reset_url}\n\n"
        "If you did not request this, you can ignore this message.\n"
    )
    return send_email(
        recipient,
        "Reset your Cacao Grade AI password",
        body,
    )
