require "json"
require "net/http"
require "set"
require "uri"
require "jekyll"

source = Dir.pwd
changed_paths = STDIN.each_line.map(&:strip).reject(&:empty?)

if changed_paths.empty?
  puts "No changed Jekyll pages to submit."
  exit
end

site = Jekyll::Site.new(Jekyll.configuration("source" => source))
site.read

changed_files = changed_paths.map { |path| File.expand_path(path, source) }.to_set
pages = site.posts.docs + site.pages
urls = pages
  .select { |page| changed_files.include?(File.expand_path(page.path)) }
  .map { |page| URI.join("#{site.config.fetch("url").sub(%r{/+\z}, "")}/", page.url).to_s }
  .uniq

if urls.empty?
  puts "No published Jekyll pages matched the changed files."
  exit
end

key_file = File.join(source, "5b12ffa958b38b167141d7da21023980.txt")
key = File.read(key_file).strip
raise "IndexNow key file is empty: #{key_file}" if key.empty?

site_url = URI.parse(site.config.fetch("url"))
endpoint = URI("https://api.indexnow.org/indexnow")

urls.each_slice(10_000) do |url_batch|
  payload = {
    host: site_url.host,
    key: key,
    keyLocation: "#{site_url}/#{File.basename(key_file)}",
    urlList: url_batch
  }

  if ENV["INDEXNOW_DRY_RUN"] == "1"
    puts JSON.pretty_generate(payload)
    next
  end

  request = Net::HTTP::Post.new(endpoint)
  request["Content-Type"] = "application/json; charset=utf-8"
  request.body = JSON.generate(payload)
  response = Net::HTTP.start(endpoint.hostname, endpoint.port, use_ssl: true) do |http|
    http.request(request)
  end

  unless %w[200 202].include?(response.code)
    raise "IndexNow submission failed (HTTP #{response.code}): #{response.body}"
  end

  puts "Submitted #{url_batch.length} URL(s) to IndexNow."
end
