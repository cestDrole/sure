# Spending broken down to subcategories, for the outflows donut's subcategory
# level. Netting is IncomeStatement::CategoryNetting's, the same as the Sankey's
# spending side: a subcategory whose refunds outweigh its spending is left out,
# and the total is the sum of the rows.
#
# Subcategories always share their parent's colour (Category#inherit_color_from_parent),
# so the rows of one parent get distinct shades of it; otherwise a family that
# groups everything under one parent would see a single-coloured ring.
class IncomeStatement::SubcategoryOutflows
  # `parent_remainder` marks spending booked on a parent directly, shown next
  # to that parent's subcategories.
  Row = Data.define(:key, :category, :amount, :color, :parent_remainder)

  # Hue step between neighbouring shades and the most a parent's shades may
  # spread, in degrees, so a few shades stay recognisably the parent's colour.
  HUE_STEP = 12.0
  MAX_HUE_SPREAD = 60.0
  # Lightness offset alternated between neighbouring shades, plus a gradual
  # drift across them so even a grey parent gets distinct shades.
  LIGHTNESS_STEP = 0.08
  LIGHTNESS_DRIFT = 0.1

  def initialize(statement, period:)
    @statement, @period = statement, period
  end

  def rows
    @rows ||= IncomeStatement::CategoryNetting.new(@statement, period: @period).groups
      .flat_map { |group| group_rows(group) }
      .sort_by { |row| -row.amount }
  end

  def total
    rows.sum(BigDecimal("0"), &:amount)
  end

  class << self
    def shades(hex, count)
      return Array.new(count, hex) if count < 2

      hue, saturation, lightness = hex_to_hsl(hex)
      spread = [ HUE_STEP * (count - 1), MAX_HUE_SPREAD ].min
      Array.new(count) do |index|
        position = index.to_f / (count - 1) - 0.5
        shifted_lightness = lightness + (index.even? ? -LIGHTNESS_STEP : LIGHTNESS_STEP) + position * LIGHTNESS_DRIFT
        hsl_to_hex((hue + position * spread) % 360, saturation, shifted_lightness.clamp(0.3, 0.72))
      end
    end

    private
      def hex_to_hsl(hex)
        r, g, b = hex.delete_prefix("#").scan(/../).map { |pair| pair.to_i(16) / 255.0 }
        max, min = [ r, g, b ].max, [ r, g, b ].min
        lightness = (max + min) / 2
        return [ 0.0, 0.0, lightness ] if max == min

        delta = max - min
        saturation = lightness > 0.5 ? delta / (2 - max - min) : delta / (max + min)
        hue = case max
        when r then ((g - b) / delta) % 6
        when g then (b - r) / delta + 2
        else (r - g) / delta + 4
        end
        [ hue * 60, saturation, lightness ]
      end

      def hsl_to_hex(hue, saturation, lightness)
        chroma = (1 - (2 * lightness - 1).abs) * saturation
        x = chroma * (1 - ((hue / 60) % 2 - 1).abs)
        m = lightness - chroma / 2
        r, g, b = case hue
        when 0...60 then [ chroma, x, 0 ]
        when 60...120 then [ x, chroma, 0 ]
        when 120...180 then [ 0, chroma, x ]
        when 180...240 then [ 0, x, chroma ]
        when 240...300 then [ x, 0, chroma ]
        else [ chroma, 0, x ]
        end
        "#" + [ r, g, b ].map { |channel| ((channel + m) * 255).round.clamp(0, 255).to_s(16).rjust(2, "0") }.join
      end
  end

  private
    def group_rows(group)
      parent = group[:category]
      children = group[:children]
        .map { |child| [ child[:category], spending(child[:net]) ] }
        .select { |_, amount| amount.positive? }
        .sort_by { |_, amount| -amount }
      direct = spending(group[:direct])

      entries = children.map { |category, amount| { key: category.id, category: category, amount: amount, parent_remainder: false } }
      if direct.positive?
        key = IncomeStatement::CategoryNetting.key(parent)
        entries << { key: children.any? ? "#{key}_direct" : key, category: parent, amount: direct, parent_remainder: children.any? }
      end

      colors = self.class.shades(parent.color.presence || Category::UNCATEGORIZED_COLOR, entries.size)
      entries.zip(colors).map { |entry, color| Row.new(**entry, color: color) }
    end

    def spending(net)
      IncomeStatement::CategoryNetting.side_amount(net, :expense)
    end
end
