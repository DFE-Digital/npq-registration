namespace :admin_users do
  desc "Archive admin users"
  task :archive, %i[admin_emails_csv dry_run] => :versioned_environment do |_t, args|
    logger = Rails.env.test? ? Rails.logger : Logger.new($stdout)
    dry_run = args[:dry_run] != "false"

    logger.info "Dry run" if dry_run

    Admin.transaction do
      CSV.foreach(args[:admin_emails_csv], headers: false) do |row|
        email = row[0]
        Admin.find_by(email: email).archive!
        logger.info "Admin user with email #{email} archived."
      end

      if dry_run
        logger.info "Dry run: rolling back"
        raise ActiveRecord::Rollback
      end
    end
  end

  desc "Downgrade super admin users to admin users"
  task :downgrade, %i[super_admin_emails_csv dry_run] => :versioned_environment do |_t, args|
    logger = Rails.env.test? ? Rails.logger : Logger.new($stdout)
    dry_run = args[:dry_run] != "false"

    logger.info "Dry run" if dry_run

    Admin.transaction do
      CSV.foreach(args[:super_admin_emails_csv], headers: false) do |row|
        email = row[0]
        admin_user = Admin.find_by(email: email)
        if admin_user&.super_admin?
          admin_user.update!(super_admin: false)
          logger.info "Super admin user with email #{email} downgraded to admin."
        else
          logger.warn "No super admin user found with email #{email}."
        end
      end

      if dry_run
        logger.info "Dry run: rolling back"
        raise ActiveRecord::Rollback
      end
    end
  end
end
