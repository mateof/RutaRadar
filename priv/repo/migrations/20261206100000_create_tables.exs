defmodule RutaRadar.Repo.Migrations.CreateTables do
  use Ecto.Migration

  def change do
    create table(:users) do
      add :username, :string, null: false
      add :display_name, :string
      add :email, :string
      add :password_hash, :string
      add :role, :string, null: false, default: "user"
      add :active, :boolean, null: false, default: true
      add :notify_telegram, :boolean, null: false, default: true
      add :notify_email, :boolean, null: false, default: false
      add :notify_connection, :boolean, null: false, default: true
      add :status_slug, :string
      add :last_login_at, :utc_datetime

      timestamps(type: :utc_datetime)
    end

    create unique_index(:users, [:username])
    create unique_index(:users, [:status_slug])

    create table(:invitations) do
      add :token_hash, :string, null: false
      add :note, :string
      add :role, :string, null: false, default: "user"
      add :created_by_id, references(:users, on_delete: :nilify_all)
      add :used_by_id, references(:users, on_delete: :nilify_all)
      add :expires_at, :utc_datetime, null: false
      add :used_at, :utc_datetime

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create unique_index(:invitations, [:token_hash])

    create table(:passkeys) do
      add :user_id, references(:users, on_delete: :delete_all), null: false
      add :name, :string, null: false
      add :credential_id, :binary, null: false
      add :cose_key, :binary, null: false
      add :sign_count, :integer, null: false, default: 0
      add :aaguid, :binary
      add :last_used_at, :utc_datetime

      timestamps(type: :utc_datetime)
    end

    create unique_index(:passkeys, [:credential_id])
    create index(:passkeys, [:user_id])

    create table(:app_settings) do
      add :public_url, :string
      add :telegram_token, :binary
      add :smtp_host, :string
      add :smtp_port, :integer
      add :smtp_security, :string
      add :smtp_username, :string
      add :smtp_password, :binary
      add :smtp_from, :string
      add :smtp_from_name, :string
      add :interval_seconds, :integer
      add :fixed_routes, :text
      add :hayahora_enabled, :boolean
      add :isp, :string
      add :tsa_url, :string
      add :retention_days, :integer

      timestamps(type: :utc_datetime)
    end

    create table(:telegram_chats) do
      add :user_id, references(:users, on_delete: :delete_all), null: false
      add :chat_id, :string, null: false
      add :username, :string
      add :first_name, :string
      add :active, :boolean, null: false, default: true
      add :linked_at, :utc_datetime

      timestamps(type: :utc_datetime)
    end

    create unique_index(:telegram_chats, [:chat_id])
    create index(:telegram_chats, [:user_id])

    create table(:telegram_link_codes) do
      add :user_id, references(:users, on_delete: :delete_all), null: false
      add :code_hash, :string, null: false
      add :expires_at, :utc_datetime, null: false
      add :used_at, :utc_datetime
      add :used_by_chat, :string

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create unique_index(:telegram_link_codes, [:code_hash])

    create table(:targets) do
      add :user_id, references(:users, on_delete: :delete_all), null: false
      add :name, :string, null: false
      add :host, :string, null: false
      add :port, :integer, null: false, default: 443
      add :path, :string, null: false, default: "/"
      add :mode, :string, null: false, default: "https"
      add :fixed_routes, :boolean, null: false, default: true
      add :enabled, :boolean, null: false, default: true
      add :notify, :boolean, null: false, default: true
      add :public, :boolean, null: false, default: false
      add :last_status, :string
      add :last_reason, :string
      add :last_checked_at, :utc_datetime
      add :status_since, :utc_datetime
      add :cert_expires_at, :utc_datetime
      add :cert_warned_at, :utc_datetime
      add :chain_head, :string

      timestamps(type: :utc_datetime)
    end

    create index(:targets, [:user_id])

    create table(:checks) do
      add :target_id, references(:targets, on_delete: :delete_all)
      add :at, :utc_datetime_usec, null: false
      add :status, :string, null: false
      add :data, :text, null: false
      add :prev_hash, :string, null: false
      add :hash, :string, null: false
    end

    create index(:checks, [:target_id, :at])
    create index(:checks, [:at])

    create table(:incidents) do
      add :target_id, references(:targets, on_delete: :delete_all)
      add :kind, :string, null: false
      add :started_at, :utc_datetime, null: false
      add :ended_at, :utc_datetime
      add :checks_count, :integer, null: false, default: 1
      add :details, :text

      timestamps(type: :utc_datetime)
    end

    create index(:incidents, [:target_id, :started_at])
    create index(:incidents, [:started_at])

    create table(:reports) do
      add :user_id, references(:users, on_delete: :delete_all), null: false
      add :title, :string, null: false
      add :from, :utc_datetime, null: false
      add :to, :utc_datetime, null: false
      add :target_ids, :text, null: false
      add :file, :string
      add :sha256, :string
      add :size, :integer
      add :tsa_time, :string
      add :tsa_status, :string
      add :checks_count, :integer
      add :incidents_count, :integer

      timestamps(type: :utc_datetime)
    end

    create index(:reports, [:user_id, :inserted_at])
  end
end
