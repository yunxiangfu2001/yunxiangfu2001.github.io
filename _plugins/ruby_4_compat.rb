# Compatibility shim for older Jekyll/Liquid versions on Ruby 4.
#
# Liquid 4.0.3 still calls `tainted?`, which was removed from Ruby 4.
# Returning false preserves the behavior modern Ruby expects because tainting
# has been deprecated and inert for several Ruby releases.
unless Object.method_defined?(:tainted?)
  class Object
    def tainted?
      false
    end
  end
end

# Sass 3.7 uses brace globs such as "{_,}breakpoint.scss" when resolving
# partial imports. On this Windows/Ruby 4 setup those globs can return no
# matches even when File APIs can read the files. Keep the workaround local to
# Jekyll builds by falling back to explicit partial/non-partial checks.
begin
  require "sass"

  module Sass
    module Importers
      class Filesystem
        unless method_defined?(:codex_original_find_real_file)
          alias_method :codex_original_find_real_file, :find_real_file

          def find_real_file(dir, name, options)
            found = codex_original_find_real_file(dir, name, options)
            return found if found

            dir = dir.gsub(File::ALT_SEPARATOR, File::SEPARATOR) unless File::ALT_SEPARATOR.nil?
            name = name.gsub(File::ALT_SEPARATOR, File::SEPARATOR) unless File::ALT_SEPARATOR.nil?

            search_name = remove_root(name)
            if split(search_name)[2].nil?
              nested_dir = File.join(dir, search_name)
              if File.directory?(nested_dir)
                nested = find_real_file(nested_dir, "index", options)
                return nested if nested
              end
            end

            possible_files(search_name).each do |candidate, syntax|
              expand_sass_import_candidate(candidate).each do |relative_path|
                full_path = if dir == "." || Sass::Util.pathname(relative_path).absolute?
                              relative_path
                            else
                              File.join(dir, relative_path)
                            end

                clean_path = Sass::Util.cleanpath(full_path).to_s
                return [clean_path, syntax] if File.file?(clean_path) && File.readable?(clean_path)
              end
            end

            nil
          end

          def expand_sass_import_candidate(candidate)
            return [candidate.sub("{_,}", "_"), candidate.sub("{_,}", "")] if candidate.include?("{_,}")

            [candidate]
          end
        end
      end
    end
  end
rescue LoadError
  # Sass is not loaded in every command path.
end

if defined?(Jekyll::Converters::Scss)
  module Jekyll
    module Converters
      class Scss
        unless method_defined?(:codex_original_sass_load_paths)
          alias_method :codex_original_sass_load_paths, :sass_load_paths

          def sass_load_paths
            paths = codex_original_sass_load_paths
            return paths unless paths.empty?

            fallback_paths = user_sass_load_paths + [sass_dir_relative_to_site_source]
            fallback_paths.map { |path| File.expand_path(path, site_source) }
                          .uniq
                          .select { |path| File.directory?(path) }
          end
        end
      end
    end
  end
end
