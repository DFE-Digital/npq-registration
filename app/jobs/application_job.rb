class ApplicationJob < ActiveJob::Base
  attr_accessor :whodunnit

  rescue_from(StandardError) do |exception|
    Sentry.capture_exception(exception)

    raise exception
  end

  around_perform do |job, actual_job_code|
    PaperTrail.request(whodunnit: job.whodunnit || "Background job: #{job.class.name}") do
      actual_job_code.call
    end
  end

  def initialize(...)
    super
    @whodunnit = capture_whodunnit
  end

  def serialize
    super.merge("whodunnit" => whodunnit)
  end

  def deserialize(job_data)
    super
    @whodunnit = job_data["whodunnit"]
  end

private

  def capture_whodunnit
    PaperTrail.request.whodunnit
  end
end
