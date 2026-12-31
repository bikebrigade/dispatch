defmodule BikeBrigade.Repo.Migrations.AddRecipientTextItemToPrograms do
  use Ecto.Migration

  def change do
    alter table(:programs) do
      add :recipient_text_item, :string
    end
  end
end
