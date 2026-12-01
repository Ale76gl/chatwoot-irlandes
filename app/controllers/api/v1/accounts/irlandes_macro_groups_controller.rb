class Api::V1::Accounts::IrlandesMacroGroupsController < Api::V1::Accounts::BaseController
  before_action :require_account_admin!, except: [:index]
  before_action :find_group, only: [:update, :destroy]

  def index
    render json: {
      payload: Current.account.irlandes_macro_groups.order(:position, :name, :id).map do |group|
        { id: group.id, name: group.name, position: group.position, macro_count: Macro.with_visibility(current_user, params).where(irlandes_macro_group_id: group.id).count }
      end
    }
  end

  def create
    group = Current.account.irlandes_macro_groups.new(group_params)
    if group.save
      render json: { payload: { id: group.id, name: group.name, position: group.position, macro_count: 0 } }, status: :created
    else
      render json: { error: group.errors.full_messages.join(', ') }, status: :unprocessable_entity
    end
  end

  def update
    if @group.update(group_params)
      render json: { payload: { id: @group.id, name: @group.name, position: @group.position, macro_count: @group.macros.count } }
    else
      render json: { error: @group.errors.full_messages.join(', ') }, status: :unprocessable_entity
    end
  end

  def destroy
    # Deleting a folder does not delete any macro. Their group_id becomes NULL.
    @group.destroy!
    head :no_content
  end

  private

  def require_account_admin!
    return if Current.account_user&.administrator?

    head :forbidden
  end

  def find_group
    @group = Current.account.irlandes_macro_groups.find(params[:id])
  end

  def group_params
    params.require(:macro_group).permit(:name, :position)
  end
end
