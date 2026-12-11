# frozen_string_literal: true

# Monkey-patch PostReader to skip posts whose content is nil
# (e.g. files blocked by antivirus on Windows).
module Jekyll
  class PostReader
    alias_method :_orig_read_publishable, :read_publishable

    def read_publishable(dir, magic_dir, matcher)
      read_content(dir, magic_dir, matcher).tap { |docs| docs.each(&:read) }
        .select do |doc|
          if doc.content.nil?
            Jekyll.logger.warn "Skipping:", "#{doc.relative_path} could not be read"
            false
          elsif doc.content.valid_encoding?
            site.publisher.publish?(doc).tap do |will_publish|
              if !will_publish && site.publisher.hidden_in_the_future?(doc)
                Jekyll.logger.debug "Skipping:", "#{doc.relative_path} has a future date"
              end
            end
          else
            Jekyll.logger.debug "Skipping:", "#{doc.relative_path} is not valid UTF-8"
            false
          end
        end
    end
  end
end
