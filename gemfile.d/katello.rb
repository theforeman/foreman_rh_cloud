gem 'katello', github: 'Katello/katello', ref: ENV.fetch('KATELLO_REF', 'master')

# Keep plugins that moved to Foreman >= 5.2 in their compatible lines for the Katello integration tests on Foreman 5.1.
gem 'foreman_ansible', '< 20.0.0'
gem 'foreman_templates', '< 13.0.0'
gem 'foreman_leapp', '< 6.0.0'
gem 'foreman_webhooks', '< 8.0.0'
gem 'foreman_openscap', '< 15.0.0'
gem 'foreman_discovery', '< 27.0.0'
gem 'foreman_bootdisk', '< 25.0.0'
gem 'foreman_theme_satellite', '< 17.0.0'
