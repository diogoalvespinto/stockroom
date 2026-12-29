require "rails_helper"

RSpec.describe "Issuing goods", type: :system do
  let(:user) { create(:user) }
  let(:lisbon) { create(:warehouse, code: "LIS", name: "Lisbon") }
  let(:gloves) { create(:item, sku: "GLV-1", name: "Gloves", unit_of_measure: "box") }

  before do
    create(:stock_movement, warehouse: lisbon, quantity: 3,
      lot: create(:lot, item: gloves, lot_number: "G-SOON", expiry_date: Date.current + 5))
    create(:stock_movement, warehouse: lisbon, quantity: 10,
      lot: create(:lot, item: gloves, lot_number: "G-LATER", expiry_date: Date.current + 50))
    create(:stock_movement, warehouse: lisbon, quantity: 99,
      lot: create(:lot, item: gloves, lot_number: "G-OLD", expiry_date: Date.yesterday))

    sign_in_as(user)
    click_link "Issue goods"
  end

  def choose_gloves
    select "GLV-1 · Gloves", from: "Item"
    click_button "Choose"
  end

  def issue(quantity)
    choose_gloves
    select "Lisbon (13 box)", from: "Warehouse"
    fill_in "Quantity", with: quantity
    fill_in "Reason (optional)", with: "ward 3"
    click_button "Issue"
  end

  it "takes from the lots that expire first and skips expired ones" do
    issue("5")

    expect(page).to have_css("[role=status]", text: "Issued 5 box of GLV-1: 3 from lot G-SOON and 2 from lot G-LATER")
    expect(page).to have_no_css("tr", text: "G-SOON")
    expect(page).to have_css("tr", text: /G-LATER.*8 box/)
    expect(page).to have_css("tr", text: /G-OLD.*Expired.*99 box/)
  end

  it "refuses to issue more than the usable stock" do
    issue("20")

    expect(page).to have_css("[role=alert]", text: "Requested 20 but only 13 available")
    expect(page).to have_field("Quantity", with: "20")
    expect(page).to have_select("Item", selected: "GLV-1 · Gloves")
    expect(page).to have_select("Warehouse", selected: "Lisbon (13 box)")
  end

  it "only offers items with usable stock, and only the warehouses that hold the chosen one" do
    porto = create(:warehouse, name: "Porto")
    create(:stock_movement, warehouse: porto, lot: create(:lot, item: create(:item, sku: "MSK-1", name: "Masks")))
    create(:stock_movement, warehouse: porto, lot: create(:lot, :expired, item: gloves))
    create(:stock_movement, warehouse: porto, lot: create(:lot, :expired, item: create(:item, sku: "OLD-1")))
    create(:item, sku: "NEW-1")
    click_link "Issue goods"

    expect(page).to have_select("Item", options: [ "Choose an item", "GLV-1 · Gloves", "MSK-1 · Masks" ])
    expect(page).to have_no_select("Warehouse")

    choose_gloves

    expect(page).to have_select("Warehouse", options: [ "Choose a warehouse", "Lisbon (13 box)" ])
  end

  it "explains when the item ran out in the meantime" do
    choose_gloves
    Stock::Issue.call(item: gloves, warehouse: lisbon, quantity: 13, user: user)
    select "Lisbon (13 box)", from: "Warehouse"
    fill_in "Quantity", with: "1"
    click_button "Issue"

    expect(page).to have_css("[role=alert]", text: "Requested 1 but only 0 available")
    expect(page).to have_text("GLV-1 has no usable stock.")
  end

  it "updates the warehouses and the quantity limit as choices are made", :js do
    porto = create(:warehouse, name: "Porto")
    create(:stock_movement, warehouse: porto, quantity: 4, lot: create(:lot, item: gloves))
    expect(page).to have_css("h1", text: "Issue goods")
    expect(page).to have_no_button("Choose")
    page.execute_script("document.querySelector('h1').dataset.untouched = 'yes'")

    select "GLV-1 · Gloves", from: "Item"
    select "Lisbon (13 box)", from: "Warehouse"
    expect(page).to have_css("#issue_quantity[max='13']")
    select "Porto (4 box)", from: "Warehouse"
    expect(page).to have_css("#issue_quantity[max='4']")
    expect(page).to have_css("h1[data-untouched=yes]")

    fill_in "Quantity", with: "5"
    click_button "Issue"
    expect(page).to have_css("#issue_quantity:invalid")

    fill_in "Quantity", with: "4"
    click_button "Issue"
    expect(page).to have_css("[role=status]", text: "Issued 4 box of GLV-1")
  end
end
