# frozen_string_literal: true

module Gitlab
  module AgentFleet
    module Keys
      Error = Class.new(StandardError)

      SECRET = /^AGE-SECRET-KEY-1[0-9A-Z]+$/
      PUBLIC = /age1[0-9a-z]+/

      class << self
        def generate
          run(%w[age-keygen -pq=false])[SECRET] || raise(Error, 'age-keygen gave no key')
        end

        def public_key(secret)
          run(%w[age-keygen -y], secret)[PUBLIC] || raise(Error, 'age-keygen gave no public key')
        end

        def encrypt(yaml, recipient, regex: '^(data|stringData)$')
          run(['sops', 'encrypt', '--age', recipient, '--encrypted-regex', regex,
            '--input-type', 'yaml', '--output-type', 'yaml', '/dev/stdin'], yaml)
        end

        private

        def run(command, input = nil)
          result = ::Gitlab::Popen.popen_with_detail(command) do |stdin|
            stdin.write(input) if input
          end
          return result.stdout if result.status.success?

          raise Error, "#{command.first}: #{result.stderr.strip}".truncate(255)
        rescue Errno::ENOENT
          raise Error, "#{command.first} is not installed"
        end
      end
    end
  end
end
