class IssuesController < ApplicationController
  def new
    @issue = IssueForm.new(item_id: params[:item_id].to_s)
    set_choices
  end

  def create
    @issue = IssueForm.new(issue_params)

    if @issue.save(user: Current.user)
      redirect_to root_path, notice: @issue.summary, status: :see_other
    else
      set_choices
      render :new, status: :unprocessable_content
    end
  end

  private
    def issue_params
      params.expect(issue: %i[item_id warehouse_id quantity reason])
    end

    def set_choices
      @items = Item.with_usable_stock.order(:sku)
      @item = Item.find_by(id: @issue.item_id)
      @warehouses = @item ? Warehouse.with_usable_stock_of(@item).order(:name) : []
    end
end
