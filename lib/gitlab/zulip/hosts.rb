# frozen_string_literal: true

module Gitlab
  module Zulip
    module Hosts
      DIRECTORY = '/pod/apphosts'

      def self.add(name)
        return unless File.directory?(DIRECTORY)

        File.open(File.join(DIRECTORY, 'groups'), File::RDWR | File::CREAT, 0o644) do |file|
          file.flock(File::LOCK_EX)
          names = file.read.split
          next if names.include?(name)

          file.rewind
          file.write("#{(names + [name]).join("\n")}\n")
          file.flush
        end
      end
    end
  end
end
