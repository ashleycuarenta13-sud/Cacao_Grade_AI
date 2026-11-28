
import getpass

from auth import hash_password
from database import get_connection

EMAIL = "staff@gmail.com"
EXPECTED_USER_ID = 6

def main():
    password = getpass.getpass("Enter new Staff password: ")
    confirm = getpass.getpass("Confirm new password: ")

    if len(password) < 8:
        print("Password must contain at least 8 characters.")
        return

    if password != confirm:
        print("Passwords do not match.")
        return

    conn = get_connection()
    cursor = conn.cursor()

    try:
        cursor.execute(
            """
            SELECT id, full_name, email, role
            FROM users
            WHERE LOWER(email) = LOWER(%s)
            """,
            (EMAIL,)
        )

        user = cursor.fetchone()

        if not user:
            raise ValueError("Staff account not found.")

        user_id, full_name, email, role = user

        if user_id != EXPECTED_USER_ID or role.lower() != "staff":
            raise ValueError("Account verification failed.")

        new_hash = hash_password(password)

        cursor.execute(
            """
            UPDATE users
            SET password_hash = %s
            WHERE id = %s
              AND LOWER(email) = LOWER(%s)
              AND LOWER(role) = 'staff'
            """,
            (new_hash, EXPECTED_USER_ID, EMAIL)
        )

        if cursor.rowcount != 1:
            raise ValueError("Password update was not completed.")

        conn.commit()
        print("Staff password successfully reset!")
        print(f"Account: {email}")

    except Exception as exc:
        conn.rollback()
        print(f"Reset failed: {exc}")

    finally:
        cursor.close()
        conn.close()


if __name__ == "__main__":
    main()
