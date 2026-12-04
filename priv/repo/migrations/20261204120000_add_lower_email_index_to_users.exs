defmodule BikeBrigade.Repo.Migrations.AddLowerEmailIndexToUsers do
  use Ecto.Migration

  # Supports Accounts.get_user_by_email/1, which looks users up case-insensitively.
  #
  # This index is intentionally non-unique: an audit for case-mismatched duplicates
  # (e.g. "A@x.com" and "a@x.com") should run before swapping it for a unique one
  # and lowercasing email on write.
  def change do
    create index(:users, ["lower(email)"], name: :users_lower_email_index)
  end
end
