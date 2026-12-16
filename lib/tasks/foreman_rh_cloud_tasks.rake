require 'rake/testtask'

# Tests
namespace :test do
  desc 'Test ForemanRhCloud'
  Rake::TestTask.new(:foreman_rh_cloud) do |t|
    test_dir = File.join(File.dirname(__FILE__), '../..', 'test')
    t.libs << ['test', test_dir]
    t.pattern = "#{test_dir}/**/*_test.rb"
    t.verbose = true
    t.warning = false
  end
end

namespace :foreman_rh_cloud do
  task :rubocop => :environment do
    begin
      require 'rubocop/rake_task'
      RuboCop::RakeTask.new(:rubocop_foreman_rh_cloud) do |task|
        task.patterns = ["#{ForemanRhCloud::Engine.root}/app/**/*.rb",
                         "#{ForemanRhCloud::Engine.root}/lib/**/*.rb",
                         "#{ForemanRhCloud::Engine.root}/test/**/*.rb"]
      end
    rescue
      puts 'Rubocop not loaded.'
    end

    Rake::Task['rubocop_foreman_rh_cloud'].invoke
  end
end

namespace :foreman_rh_cloud do
  namespace :swagger_ui do
    desc 'Copy swagger-ui-dist assets for IoP API documentation'
    task compile: :environment do
      require 'fileutils'

      begin
        plugin_node_modules = File.join(Gem::Specification.find_by_name('foreman_rh_cloud').gem_dir, 'node_modules', 'swagger-ui-dist')
      rescue Gem::MissingSpecError
        plugin_node_modules = nil
      end
      foreman_node_modules = File.join(Dir.pwd, 'node_modules', 'swagger-ui-dist')
      source_dir = [plugin_node_modules, foreman_node_modules].compact.find { |d| File.directory?(d) }

      unless source_dir
        warn 'swagger-ui-dist not found in node_modules, skipping IoP API doc assets'
        next
      end

      dest_dir = File.join(Dir.pwd, 'public', 'webpack', 'swagger-ui')
      FileUtils.mkdir_p(dest_dir)
      %w[swagger-ui-bundle.js swagger-ui-standalone-preset.js swagger-ui.css].each do |file|
        src = File.join(source_dir, file)
        FileUtils.cp(src, File.join(dest_dir, file)) if File.exist?(src)
      end
    end
  end
end

if Rake::Task.task_defined?('assets:precompile')
  Rake::Task['assets:precompile'].enhance(['foreman_rh_cloud:swagger_ui:compile'])
end

Rake::Task[:test].enhance ['test:foreman_rh_cloud']

load 'tasks/jenkins.rake'
if Rake::Task.task_defined?(:'jenkins:unit')
  Rake::Task['jenkins:unit'].enhance ['test:foreman_rh_cloud', 'foreman_rh_cloud:rubocop']
end
