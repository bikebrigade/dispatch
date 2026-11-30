defmodule BikeBrigade.Repo.Migrations.AddShortCodeToPrograms do
  use Ecto.Migration

  def change do
    alter table(:programs) do
      add :short_code, :string
    end
  end
end
