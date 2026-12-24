# frozen_string_literal: true

# The port a worker Ractor answers on is version-specific: Ruby 3.x answers
# only #take, Ruby 4 answers only #value. Never call either directly in a spec.
def ractor_result(port)
  port.respond_to?(:value) ? port.value : port.take
end
