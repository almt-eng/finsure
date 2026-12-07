# The assistant answers in Markdown; Telegram renders a small HTML subset. This keeps bold,
# italics, code and links, turns headings into bold lines and list markers into bullets, and
# escapes everything else, so a reply can never break the message's markup.
module Telegram::Formatter
  module_function

  def markdown_to_html(text)
    escaped = ERB::Util.html_escape(text.to_s.strip).to_str
    escaped
      .gsub(/```\w*\n?(.*?)```/m) { "<pre>#{::Regexp.last_match(1).strip}</pre>" }
      .gsub(/`([^`\n]+)`/) { "<code>#{::Regexp.last_match(1)}</code>" }
      .gsub(/^\#{1,6}\s+(.+)$/) { "<b>#{::Regexp.last_match(1).strip}</b>" }
      .gsub(/\*\*(.+?)\*\*|__(.+?)__/) { "<b>#{::Regexp.last_match(1) || ::Regexp.last_match(2)}</b>" }
      .gsub(/(?<![*\w])\*(?!\s)([^*\n]+?)\*(?!\*)/) { "<i>#{::Regexp.last_match(1)}</i>" }
      .gsub(/\[([^\]]+)\]\((https?:\/\/[^)\s]+)\)/) { %(<a href="#{::Regexp.last_match(2)}">#{::Regexp.last_match(1)}</a>) }
      .gsub(/^[ \t]*[-*][ \t]+/, "• ")
      .gsub(/^\|?[\s:|-]+\|[\s:|-]*$\n?/, "")
  end

  # The same text with no markup, for when Telegram refuses the HTML.
  def plain(text) = text.to_s.gsub(/<[^>]+>/, "").then { CGI.unescapeHTML(_1) }
end
