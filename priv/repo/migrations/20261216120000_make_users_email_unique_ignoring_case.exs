defmodule BikeBrigade.Repo.Migrations.MakeUsersEmailUniqueIgnoringCase do
  use Ecto.Migration

  # Fails if two users' emails differ only in case. Find them, and emails with
  # stray spaces that sign-in by email can't match, first with:
  #   SELECT lower(email), count(*) FROM users GROUP BY 1 HAVING count(*) > 1;
  #   SELECT id, email FROM users WHERE email <> btrim(email);
  def up do
    # An earlier, unmerged version of this branch made a non-unique index with this name
    drop_if_exists index(:users, ["lower(email)"], name: :users_lower_email_index)
    create unique_index(:users, ["lower(email)"], name: :users_lower_email_index)
    drop index(:users, [:email])
  end

  def down do
    create unique_index(:users, [:email])
    drop index(:users, ["lower(email)"], name: :users_lower_email_index)
  end
end
