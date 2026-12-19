# frozen_string_literal: true

module AutohandSDK
  class EventQueue
    DEFAULT_LIMIT = 1_024

    def initialize(limit: DEFAULT_LIMIT, overflow: :drop_oldest)
      raise ArgumentError, "event queue limit must be positive" unless limit.positive?

      @limit = limit
      @buffer = Array.new(limit)
      @head = 0
      @size = 0
      @mutex = Mutex.new
      @condition = ConditionVariable.new
      @closed = false
      @overflow = overflow
      @error = nil
      @woken = false
    end

    def push(item)
      @mutex.synchronize do
        return if @closed

        if @overflow == :error && @size >= @limit
          @error = TransportError.new("Prompt event queue overflow (limit #{@limit})")
          @closed = true
          clear_unlocked
          @condition.broadcast
          return
        end

        if @size < @limit
          write_index = (@head + @size) % @limit
          @buffer[write_index] = item
          @size += 1
        else
          @buffer[@head] = item
          @head = (@head + 1) % @limit
        end
        @condition.signal
      end
    end

    def pop(timeout: nil, wake_on_signal: false)
      deadline = timeout && (Process.clock_gettime(Process::CLOCK_MONOTONIC) + timeout)

      @mutex.synchronize do
        raise @error if @error

        while @size.zero? && !@closed
          if wake_on_signal && @woken
            @woken = false
            return nil
          end
          if deadline
            remaining = deadline - Process.clock_gettime(Process::CLOCK_MONOTONIC)
            return nil if remaining <= 0

            @condition.wait(@mutex, remaining)
          else
            @condition.wait(@mutex)
          end
          raise @error if @error
        end

        @woken = false if wake_on_signal
        shift_unlocked
      end
    end

    def wake
      @mutex.synchronize do
        @woken = true
        @condition.broadcast
      end
    end

    def close
      @mutex.synchronize do
        @closed = true
        @condition.broadcast
      end
    end

    def closed?
      @mutex.synchronize { @closed }
    end

    def clear
      @mutex.synchronize { clear_unlocked }
    end

    def size
      @mutex.synchronize { @size }
    end

    def drain
      @mutex.synchronize do
        items = Array.new(@size) { |offset| @buffer[(@head + offset) % @limit] }
        clear_unlocked
        items
      end
    end

    private

    def shift_unlocked
      return nil if @size.zero?

      item = @buffer[@head]
      @buffer[@head] = nil
      @head = (@head + 1) % @limit
      @size -= 1
      item
    end

    def clear_unlocked
      @buffer.fill(nil) if @size.positive?
      @head = 0
      @size = 0
    end
  end
end
