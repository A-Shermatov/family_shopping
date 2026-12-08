from functools import lru_cache
from typing import Literal

from pydantic import Field, SecretStr
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    app_env: Literal["dev", "test", "prod"] = "dev"
    app_name: str = "Family Shopping API"
    log_level: str = "INFO"
    cors_origins: list[str] = Field(default_factory=list)
    # Trust X-Forwarded-For from the reverse proxy when resolving client IPs.
    trust_proxy_headers: bool = True

    # MySQL
    db_host: str = "localhost"
    db_port: int = 3306
    db_user: str = "family"
    db_password: SecretStr = SecretStr("family")
    db_name: str = "family_shopping"
    db_pool_min: int = 1
    db_pool_max: int = 10

    # JWT
    jwt_secret: SecretStr = SecretStr("change-me")
    jwt_algorithm: str = "HS256"
    jwt_access_ttl_minutes: int = 15
    jwt_refresh_ttl_days: int = 30

    # Phone auth
    default_phone_region: str = "TJ"
    # false: registration needs no SMS code (until an SMS provider is connected).
    phone_verification: bool = True
    # "disabled": no SMS at all; password recovery goes through a platform admin.
    sms_provider: Literal["console", "disabled"] = "console"
    otp_ttl_minutes: int = 5
    otp_max_attempts: int = 5
    otp_resend_seconds: int = 60

    # Push notifications
    push_provider: Literal["log", "fcm"] = "log"
    fcm_project_id: str | None = None
    fcm_credentials_file: str | None = None
    worker_poll_seconds: float = 2.0
    # Local time zone of the families: month boundaries for budgets, «today» for repeating items.
    app_timezone: str = "Asia/Dushanbe"
    worker_batch_size: int = 50

    # Base URL used in invite deep links: {public_app_url}/join/{code}
    public_app_url: str = "https://family.example.com"

    # Receipts
    receipts_dir: str = "/data/receipts"
    max_receipt_mb: int = 10

    @property
    def sms_available(self) -> bool:
        return self.sms_provider != "disabled"

    @property
    def is_test(self) -> bool:
        return self.app_env == "test"


@lru_cache
def get_settings() -> Settings:
    return Settings()
