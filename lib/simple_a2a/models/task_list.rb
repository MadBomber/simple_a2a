# frozen_string_literal: true

module A2A
  module Models
    # One page of ListTasks results.
    class TaskList < Base
      include Enumerable

      attribute :tasks,           type: [Task], default: -> { [] }
      attribute :next_page_token, default: ""
      attribute :page_size
      attribute :total_size

      def each(&) = tasks.each(&)
      def size    = tasks.size
      alias length size

      def empty? = tasks.empty?


      # True when next_page_token leads to more tasks.
      def more? = !next_page_token.to_s.empty?
    end
  end
end
