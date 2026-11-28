require "test_helper"

class IncomeStatement::SubcategoryOutflowsTest < ActiveSupport::TestCase
  include EntriesTestHelper

  setup do
    @family = families(:empty)
    @account = @family.accounts.create!(name: "Checking", currency: "USD", balance: 0, accountable: Depository.new)
    @month = Date.new(2024, 2, 1)
    @parent = @family.categories.create!(name: "Expenses", color: "#e99537")
    @bills = @family.categories.create!(name: "Bills", parent: @parent)
    @travel = @family.categories.create!(name: "Travel", parent: @parent)
  end

  test "splits a parent into its subcategories and the spending booked on the parent itself" do
    transaction(300, @bills)
    transaction(200, @travel)
    transaction(50, @parent)

    rows = breakdown.rows

    assert_equal [ @bills.id, @travel.id, "#{@parent.id}_direct" ], rows.map(&:key)
    assert_equal [ 300, 200, 50 ], rows.map { |row| row.amount.to_i }
    assert_equal [ false, false, true ], rows.map(&:parent_remainder)
    assert_equal 550, breakdown.total
  end

  test "gives one parent's rows distinct colours although subcategories inherit the parent colour" do
    transaction(300, @bills)
    transaction(200, @travel)

    colors = breakdown.rows.map(&:color)

    assert_equal 2, colors.uniq.size
    colors.each { |color| assert_match(/\A#[0-9a-f]{6}\z/, color) }
  end

  test "a category without subcategory spending keeps its own key and colour" do
    standalone = @family.categories.create!(name: "Groceries", color: "#4da568")
    transaction(80, standalone)

    row = breakdown.rows.sole

    assert_equal standalone.id, row.key
    assert_equal "#4da568", row.color
    assert_not row.parent_remainder
  end

  test "a subcategory whose refunds outweigh its spending is left out of the total" do
    transaction(300, @bills)
    transaction(-40, @travel)

    assert_equal [ @bills.id ], breakdown.rows.map(&:key)
    assert_equal 300, breakdown.total
  end

  test "uncategorized spending is a row of its own" do
    create_transaction(account: @account, amount: 25, date: @month)

    row = breakdown.rows.sole

    assert row.category.uncategorized?
    assert_equal 25, row.amount
  end

  test "shades spread one colour into distinct valid colours" do
    shades = IncomeStatement::SubcategoryOutflows.shades("#e99537", 11)

    assert_equal 11, shades.size
    assert_equal 11, shades.uniq.size
    assert_equal [ "#e99537" ], IncomeStatement::SubcategoryOutflows.shades("#e99537", 1)
  end

  private
    def transaction(amount, category)
      create_transaction(account: @account, amount: amount, category: category, date: @month)
    end

    def breakdown
      IncomeStatement::SubcategoryOutflows.new(IncomeStatement.new(@family), period: Period.custom(start_date: @month, end_date: @month.end_of_month))
    end
end
