module RequestHelpers
  def auth_headers(user)
    { 'Authorization' => "Bearer #{JwtAuth::JsonWebToken.encode(id: user.id)}" }
  end

  def api_get(path, user:, params: {})
    get "/core_data#{path}", params: params, headers: auth_headers(user)
  end

  def api_post(path, user:, params: {})
    post "/core_data#{path}", params: params, headers: auth_headers(user), as: :json
  end

  def api_put(path, user:, params: {})
    put "/core_data#{path}", params: params, headers: auth_headers(user), as: :json
  end

  def json
    response.parsed_body
  end
end
