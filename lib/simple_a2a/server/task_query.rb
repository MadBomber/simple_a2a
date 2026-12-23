# frozen_string_literal: true

require "base64"

module A2A
  module Server
    # Filters, orders and pages tasks for ListTasks (spec 3.1.4).
    class TaskQuery
      DEFAULT_PAGE_SIZE = 50
      PAGE_SIZES        = (1..100)

      def initialize(params)
        @context_id        = presence(params["contextId"])
        @status            = Params.enum(params, "status", Models::Types::TaskState::ALL)
        @page_size         = Params.integer(params, "pageSize", PAGE_SIZES) || DEFAULT_PAGE_SIZE
        @history_length    = Params.history_length(params)
        @after             = Params.time(params, "statusTimestampAfter")
        @include_artifacts = params["includeArtifacts"] == true
        @cursor            = decode(presence(params["pageToken"]))
      end


      # @param tasks [Array<Models::Task>]
      # @return [Hash] a ListTasksResponse
      def call(tasks)
        matches = tasks.select { |task| match?(task) }.sort_by { |task| sort_key(task) }
        rest    = @cursor ? matches.select { |task| (sort_key(task) <=> @cursor).positive? } : matches
        page    = rest.first(@page_size)

        {
          "tasks" => page.map { |task| render(task) },
          "nextPageToken" => rest.size > page.size ? encode(page.last) : "",
          "pageSize" => page.size,
          "totalSize" => matches.size
        }
      end

      private

      def match?(task)
        (@context_id.nil? || task.context_id == @context_id) &&
          (@status.nil? || task.state == @status) &&
          (@after.nil? || updated_at(task) >= @after)
      end


      def render(task)
        task.to_response(history_length: @history_length, include_artifacts: @include_artifacts)
      end


      # Newest first; the id settles ties so that paging is stable.
      def sort_key(task)
        [-updated_at(task).to_r, task.id]
      end


      def updated_at(task)
        Time.parse(task.status.timestamp.to_s)
      rescue ArgumentError
        Time.at(0)
      end


      def encode(task)
        Base64.urlsafe_encode64(JSON.generate([updated_at(task).to_r.to_s, task.id]), padding: false)
      end


      def decode(token)
        return unless token

        JSON.parse(Base64.urlsafe_decode64(token)) => [String => time, String => id]
        [-Rational(time), id]
      rescue ArgumentError, ZeroDivisionError, JSON::ParserError, NoMatchingPatternError
        raise JsonRpc::InvalidParamsError.new("pageToken is not valid", field: "pageToken")
      end


      def presence(value)
        value unless value.to_s.empty?
      end
    end
  end
end
